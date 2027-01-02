/// IR-native `ZorphyEntityDescriptor<T>` emitter for the v3 archetypes
/// (issue #251 / ZRP-003).
///
/// A generic container (`ZfaStore`, `ZfaDocument<T>`) needs an entity's
/// principal key, fields, diff, patch and wire codec at runtime, but Dart AOT
/// has no `dart:mirrors` — the type alone cannot yield them. This emitter
/// closes that gap the same way [LensEmitter] closes the lens gap: it reads the
/// resolved [PolymorphicIr] and emits, for every emittable `@ZorphyEntity`
/// node,
///
/// 1. a `static const <Entity>descriptor = _<Entity>Descriptor();` field spliced
///    INTO the generated class (through [PolymorphicClassEmitter]'s
///    `extraFields` hook), and
/// 2. a top-level `final class _<Entity>Descriptor implements ZorphyEntityDescriptor<<Entity>>` appended to the library fragment.
///
/// The descriptor is the first generic seam over two STATIC surfaces the
/// composer already emits: `fromWire` (a static on the entity) and `diff` (a
/// static on `<Entity>Patch`). The generated class closes over both, so a caller
/// holding only `ZorphyEntityDescriptor<T>` round-trips an entity it never names
/// concretely — no `runtimeType` switch, no reflective field lookup, valid
/// under AOT.
///
/// What is emitted per node is exactly what needs the concrete type:
/// `typeName`, `principalKeyFields`, `fields`, `diff`, `applyPatch`, `toWire`,
/// `fromWire`, `encodeKey`, `validateKey`, `keyDigest`, `keyComponent` — plus
/// `principalKeyField`/`principalKeyOf` on a scalar identity, where they live
/// on `ZorphySingleKeyDescriptor`. The rest of the interface (`fieldByPath`,
/// `conflictingPaths`, `composePatches`) has reflection-free DEFAULT
/// implementations over those, so the generated class stays minimal and the
/// contract lives in one place.
library;

import 'package:analyzer/dart/ast/token.dart' show Keyword;
import 'package:code_builder/code_builder.dart';

import '../ast/type_ref.dart';
import '../parser/polymorphic_ir.dart';
import '../helpers.dart' as helpers;
import 'emission_name_helpers.dart';

part 'entity_descriptor_generator/public_api.dart';
part 'entity_descriptor_generator/indexes_class.dart';
part 'entity_descriptor_generator/statics.dart';
part 'entity_descriptor_generator/type_helpers.dart';
part 'entity_descriptor_generator/key_helpers.dart';
part 'entity_descriptor_generator/field_helpers.dart';
part 'entity_descriptor_generator/diff_helpers.dart';
part 'entity_descriptor_generator/sections_a.dart';
part 'entity_descriptor_generator/sections_b.dart';

/// Emits the v3 `ZorphyEntityDescriptor` surface for every emittable entity.
final class EntityDescriptorGenerator {
  /// Creates a descriptor generator over [ir], the whole library graph — a
  /// node's visible payload walks its ancestors, so the emitter needs every
  /// node, not just the one it is emitting.
  ///
  /// [pointerConstNames] is the field-name -> JSON-Pointer-constant allocation
  /// the owning entity class DECLARES (see
  /// `JsonPointerEmitter.pointerConstNames`), keyed by `className`. A key
  /// violation reports its component's pointer through that constant instead of
  /// re-emitting the `'/field'` literal, so one field carries exactly ONE
  /// pointer literal in the generated library (arrrrny/zorphy#802, #803). An
  /// absent entry (an emitter driven without an allocation) keeps the literal.
  const EntityDescriptorGenerator(
    this.ir, {
    this.migrateWire,
    this.pointerConstNames = const {},
    this.localQualNames,
  });

  /// The whole resolved library graph.
  final PolymorphicIr ir;

  /// When non-null, the descriptor rebuild switches reference only the nodes
  /// this library declares (issue #1383); a cross-library leaf is left to a
  /// fallback arm instead of being named here (its part does not declare it).
  final Set<String>? localQualNames;

  /// field name -> `static const String <name>Pointer` member name, per
  /// `className` — the allocation the entity class declares.
  final Map<String, Map<String, String>> pointerConstNames;

  /// Optional fallback upcaster when a node does not carry its own
  /// `node.migrateWire`.
  final Map<String, Object?> Function(
    Map<String, Object?> raw,
    int fromVersion,
  )?
  migrateWire;

  Class _buildDescriptorClass(ZorphyNodeIr node) {
    final name = node.cleanName;
    // The pointer constants the ENTITY class declares for this node, keyed by
    // field name (empty when the emitter was driven without an allocation).
    final pointerConsts =
        pointerConstNames[nodeMapKey(node)] ??
        pointerConstNames[node.className] ??
        const {};
    final keyFields = node.principalKeyFields;
    final singleKey = keyFields.length == 1;
    final fields = _visibleFields(node);
    final byName = {for (final field in fields) field.name: field};
    // A principal key may be COMPUTED rather than stored (issue #972): the
    // getter is a real member of the class, so it is a valid key surface even
    // though it is not payload. Its write bridge cannot rebuild through
    // `copyWith` (there is no parameter for it), so it degrades to the entity
    // itself — the same no-op the resolvePath arm uses for a computed member.
    final computedByName = <String, _DescriptorField>{
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final getter in owner.computedGetters)
          getter.name: _DescriptorField(
            name: getter.name,
            type: concreteTypeName(getter.returnType ?? 'Object?'),
          ),
    };
    final keyDescriptors = [
      for (final key in keyFields)
        if (byName[key] case final field?)
          field
        else if (computedByName[key] case final field?)
          field
        else
          throw StateError(
            '$name principalKey "$key" names no visible field; the resolver '
            'reports ZORPHY_E001 before emission',
          ),
    ];

    // Every descriptor field carries a write bridge (zorphy#301): the value is
    // widened to `Object?` by the `ZorphyDescriptorField<T, Object?>` slot, so
    // the generated closure casts it to the field's real type and rebuilds
    // through copyWith (a sealed root dispatches to its concrete leaf). A
    // correctly typed value writes through; a mistyped one raises TypeError.
    //
    // The emitted name is the transparent `ZorphyDescriptorField` alias, not
    // bare `Field`: a generated part is directive-free and can only name
    // symbols its owner imports, and a library importing only zuraffa_core
    // does not have `Field` in scope (its barrel hides it, #2618) — #1667.
    String fieldDescriptor(_DescriptorField field, {bool writable = true}) =>
        "ZorphyDescriptorField<$name, Object?>(${dartStringLiteral(field.name)}, "
        '(entity) => entity.${field.name}, '
        '(entity, value) => '
        '${writable ? _rebuild(node, field.name, field.type, localQualNames: localQualNames) : 'entity'})';

    final fieldsList = '[${fields.map(fieldDescriptor).join(', ')}]';
    // A @ZorphyValue has no identity and no patch: its descriptor carries only
    // the shared type-descriptor surface (arrrrny/zorphy#1167).
    final identity = node.archetype == ArchetypeKind.entity;

    return Class((c) {
      c.name = '_${name}Descriptor';
      c.modifier = ClassModifier.final$;
      c.implements.add(referType(_descriptorType(node)));
      // Issue #1274: the opt-in capability interfaces a CURRENT descriptor
      // declares, so the #1041 extension seam reaches the new members on a
      // fresh part while a part generated before them stays source-compatible.
      // A @ZorphyValue has no identity and no patch, so it declares none.
      if (identity) {
        c.implements
          ..add(referType('ZorphyPatchWireDecodable<$name>'))
          ..add(referType('ZorphyKeyMapDigestible<$name>'))
          ..add(
            referType(
              singleKey
                  ? 'ZorphySingleKeyDigestible<$name>'
                  : 'ZorphyCompositeKeyDigestible<$name, ${name}Key>',
            ),
          );
      }
      c.docs.add(
        identity
            ? '/// The reflection-free descriptor for [$name] (issue #251).'
            : '/// The reflection-free value descriptor for [$name] '
                  '(arrrrny/zorphy#1167).',
      );
      _descriptorSectionsA(
        c,
        node: node,
        name: name,
        identity: identity,
        pointerConsts: pointerConsts,
        keyFields: keyFields,
        singleKey: singleKey,
        byName: byName,
        keyDescriptors: keyDescriptors,
        fieldDescriptor: fieldDescriptor,
      );
      _descriptorSectionsB(
        c,
        node: node,
        name: name,
        identity: identity,
        pointerConsts: pointerConsts,
        keyFields: keyFields,
        singleKey: singleKey,
        fields: fields,
        keyDescriptors: keyDescriptors,
        fieldsList: fieldsList,
      );
      _descriptorSectionsC(c, name: name, identity: identity, fields: fields);
      // issue #1450: the tokenized pointer resolver — flat fields plus every
      // nested leaf (RFC 6901 pointer, wire key, nested bridges). The public
      // `fields` stays flat; this private list is what fieldByPath walks.
      final lookup = _descriptorLookupEntriesWithWire(
        node,
        ir,
        localQualNames: localQualNames,
        pointerConsts: pointerConsts,
        rebuild:
            (
              n,
              f,
              t, {
              String value = 'value',
              bool cast = true,
              Set<String>? localQualNames,
            }) => _rebuild(
              n,
              f,
              t,
              value: value,
              cast: cast,
              localQualNames: localQualNames,
            ),
      );
      c.fields.add(
        Field(
          (f) => f
            ..name = '_descriptorAllFields'
            ..static = true
            ..type = referType('List<ZorphyDescriptorField<$name, Object?>>')
            ..modifier = FieldModifier.final$
            ..assignment = Code('[${lookup.fieldConstructors.join(', ')}]'),
        ),
      );
      c.fields.add(
        Field(
          (f) => f
            ..name = '_descriptorPointers'
            ..static = true
            ..type = referType('List<String>')
            ..modifier = FieldModifier.final$
            ..assignment = Code('[${lookup.pointers.join(', ')}]'),
        ),
      );
      c.fields.add(
        Field(
          (f) => f
            ..name = '_descriptorWirePointers'
            ..static = true
            ..type = referType('List<String>')
            ..modifier = FieldModifier.final$
            ..assignment = Code('[${lookup.wirePointers.join(', ')}]'),
        ),
      );
      c.methods.add(
        Method(
          (m) => m
            ..name = '_descriptorByPointer'
            ..static = true
            ..returns = referType('ZorphyDescriptorField<$name, Object?>?')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'pointer'
                  ..type = referType('String'),
              ),
            )
            ..body = Code(
              'final trimmed = '
              'pointer.startsWith(\'/\') ? pointer.substring(1) : pointer;\n'
              'final tokens = trimmed.split(\'/\')\n'
              '  .map((t) => t.replaceAll(\'~1\', \'/\').replaceAll(\'~0\', \'~\'))\n'
              '  .toList();\n'
              'final canonical = \'/\${tokens.join(\'/\')}\';\n'
              'for (var i = 0; i < _descriptorAllFields.length; i++) {\n'
              '  if (_descriptorPointers[i] == canonical ||\n'
              '      _descriptorWirePointers[i] == canonical) {\n'
              '    return _descriptorAllFields[i];\n'
              '  }\n'
              '}\n'
              'return null;',
            ),
        ),
      );
    });
  }
}

/// One visible field of the emitting node. The name drives the read/write
/// closures (`entity.<name>` / `copyWith(<name>: …)`); the declared type is the
/// target of the write bridge's `as` cast, which keeps a widened `Object?`
/// write type-safe (zorphy#301).
final class _DescriptorField {
  final String name;
  final String type;

  const _DescriptorField({required this.name, required this.type});
}

/// The fields `fieldByPath` must be able to address (issue #1450): every flat
/// visible field PLUS every nested `@ZorphyEntity`/`@ZorphyValue` leaf,
/// flattened to its RFC 6901 pointer with a nested get/set bridge. The public
/// [ZorphyTypeDescriptor.fields] stays flat/declared; this combined list is
/// private to the generated descriptor and is what the tokenized lookup walks.
///
/// Entries carry their wire key (`jsonKey`, honouring
/// `@ZorphyField(wireName:)`), their RFC 6901 pointer, and read/write closures.
/// Nested leaves reuse the `_nestedAccessor`/`_nestedSetter`/`_rebuild` bridges
/// the index emitter uses, so a write through a nested pointer rebuilds exactly
/// like an indexed path does.
/// The write-bridge rebuild seam shared by the lookup helpers (issue #1450).
typedef _Rebuild = String Function(
  ZorphyNodeIr node,
  String field,
  String type, {
  String value,
  bool cast,
  Set<String>? localQualNames,
});

/// The descriptor lookup entries (issue #1450): every visible field plus every
/// nested leaf, as three ALIGNED lists — the field constructor code, its RFC
/// 6901 pointer with Dart names and its RFC 6901 pointer with WIRE names (both
/// slash-separated, so `fieldByPath` accepts either spelling of a nested key).
///
/// Parallel lists, not a record type: code_builder's `referType` cannot parse
/// a named-field record type and emits malformed generated code (which in turn
/// breaks dart_style), so the entries stay as plain code + string lists.
({
  List<String> fieldConstructors,
  List<String> pointers,
  List<String> wirePointers,
})
_descriptorLookupEntriesWithWire(
  ZorphyNodeIr root,
  PolymorphicIr ir, {
  required Set<String>? localQualNames,
  required Map<String, String> pointerConsts,
  required _Rebuild rebuild,
}) {
  final fields = <String>[];
  final pointers = <String>[];
  final wire = <String>[];
  _collectEntries(
    root,
    root,
    ir,
    localQualNames,
    '',
    const <ZorphyIndexPathSegment>[],
    <String>[],
    <String>{},
    fields,
    pointers,
    wire,
    pointerConsts,
    rebuild,
  );
  return (fieldConstructors: fields, pointers: pointers, wirePointers: wire);
}

void _collectEntries(
  ZorphyNodeIr root,
  ZorphyNodeIr node,
  PolymorphicIr ir,
  Set<String>? localQualNames,
  String prefix,
  List<ZorphyIndexPathSegment> segments,
  List<String> wirePath,
  Set<String> visited,
  List<String> outFields,
  List<String> outPointers,
  List<String> outWire,
  Map<String, String> pointerConsts,
  _Rebuild rebuild,
) {
  for (final field in node.fields) {
    if (node.isComputedMember(field.name) || field.isIgnored) continue;
    final path = prefix.isEmpty ? field.name : '$prefix.${field.name}';
    final wirePathForField = [...wirePath, field.wireName ?? field.name];
    // Mapped generated type (strips the source `$` prefix, applies
    // nullability) — matches `_visibleFields`/the existing `fields` getter so
    // the emitted cast compiles (issue #1450). The IR lookup below still uses
    // the raw type.
    final castType = concreteTypeName(
      field.emitsQuestionMark ? '${field.type}?' : field.type,
    );
    final segs = [
      ...segments,
      ZorphyIndexPathSegment(
        name: field.name,
        type: castType,
        isNullable: field.isNullable,
      ),
    ];
    final nested = ir.nodeFor(field.type);
    final isContainer =
        nested != null &&
        (nested.archetype == ArchetypeKind.entity ||
            nested.archetype == ArchetypeKind.value) &&
        // A sealed/abstract nested root (a union root, say) has no `copyWith`
        // on its declared type, so a nested leaf under it cannot rebuild; only
        // a concrete leaf's `copyWith` accepts the write.
        nested.isConcreteLeaf &&
        nested.fields.isNotEmpty &&
        visited.add(nested.cleanName);
    if (isContainer) {
      try {
        _collectEntries(
          root,
          nested,
          ir,
          localQualNames,
          path,
          segs,
          wirePathForField,
          visited,
          outFields,
          outPointers,
          outWire,
          pointerConsts,
          rebuild,
        );
      } finally {
        visited.remove(nested.cleanName);
      }
      continue;
    }
    final pointer = '/${path.split('.').join('/')}';
    final wirePointer = '/${wirePathForField.join('/')}';
    final get = prefix.isEmpty ? 'entity.${field.name}' : _nestedChainGet(segs);
    final set = prefix.isEmpty
        ? rebuild(node, field.name, castType, localQualNames: localQualNames)
        : _nestedChainSet(
            root,
            segs,
            castType,
            localQualNames: localQualNames,
            rebuild: rebuild,
          );
    // Field.get/set are closures (they receive the entity and the widened
    // value), so emit them as such — a bare expression here would not
    // type-check against the Field slots (issue #1450).
    final getClosure = '(entity) => $get';
    final setClosure = '(entity, value) => $set';
    outFields.add(
      '(ZorphyDescriptorField<${root.cleanName}, Object?>('
      '${dartStringLiteral(field.name)}, $getClosure, $setClosure))',
    );
    // Reference the entity's own `#802` pointer constant for a top-level
    // field instead of re-emitting the literal (#803: exactly one '/id'
    // literal in the composed library, in the declaration). Nested leaves
    // have no composite constant, so they keep the literal (correct — it
    // duplicates no constant).
    final topLevelConst = prefix.isEmpty ? pointerConsts[field.name] : null;
    final wireName = field.wireName ?? field.name;
    final wireConst = (prefix.isEmpty && wireName == field.name)
        ? topLevelConst
        : null;
    outPointers.add(
      topLevelConst != null
          ? '${root.cleanName}.$topLevelConst'
          : dartStringLiteral(pointer),
    );
    outWire.add(
      wireConst != null
          ? '${root.cleanName}.$wireConst'
          : dartStringLiteral(wirePointer),
    );
  }
}

String _nestedChainGet(List<ZorphyIndexPathSegment> segs) {
  final leaf = segs.last.name;
  final intermediates = segs.sublist(0, segs.length - 1);
  final guards = <String>[];
  var path = 'entity';
  for (final s in intermediates) {
    final next = '$path.${s.name}';
    if (s.isNullable) {
      guards.add('$next != null');
      path = '$next!';
    } else {
      path = next;
    }
  }
  final chain = '$path.$leaf';
  if (guards.isEmpty) return chain;
  return '${guards.join(' && ')} ? $chain : null';
}

/// The write bridge for a nested leaf at [segments]: rebuild the containers
/// outward through `copyWith` then the root (mirrors `_nestedSetter`).
///
/// Emitted as a single expression so the setter closure stays expression-bodied
/// like the flat ones (a block-bodied arrow with `return` does not type-check
/// against the `Field.set` slot — regression from the #1450 fix, see
/// `test/emission/issue_821_nested_contract_mock_seed_test.dart`). Nullable
/// intermediates are guarded with an inline `cond ? rebuilt : entity` instead
/// of locals + early `return`.
String _nestedChainSet(
  ZorphyNodeIr root,
  List<ZorphyIndexPathSegment> segments,
  String leafType, {
  required Set<String>? localQualNames,
  required _Rebuild rebuild,
}) {
  if (segments.length <= 1) {
    return rebuild(
      root,
      segments.first.name,
      leafType,
      localQualNames: localQualNames,
    );
  }
  final containers = <String>[];
  final guards = <String>[];
  var path = 'entity';
  for (var i = 0; i < segments.length - 1; i++) {
    final expression = '$path.${segments[i].name}';
    if (segments[i].isNullable) {
      guards.add('$expression != null');
      path = '$expression!';
    } else {
      path = expression;
    }
    containers.add(path);
  }
  // Issue #1763 / #1765: a nested leaf typed `Object?` must not emit
  // `value as Object?` — that cast cannot narrow and is rejected as
  // unnecessary_cast by `dart analyze --fatal-infos` on the generated part.
  // Route through `narrowingCast`, matching the parallel index writer.
  var inner = helpers.narrowingCast('value', leafType);
  for (var i = segments.length - 2; i >= 0; i--) {
    inner = '${containers[i]}.copyWith(${segments[i + 1].name}: $inner)';
  }
  final rebuilt = rebuild(
    root,
    segments.first.name,
    segments.first.type,
    value: inner,
    cast: false,
    localQualNames: localQualNames,
  );
  if (guards.isEmpty) return rebuilt;
  return '${guards.join(' && ')} ? $rebuilt : entity';
}
