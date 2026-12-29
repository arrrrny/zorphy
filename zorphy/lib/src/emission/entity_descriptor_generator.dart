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
    // widened to `Object?` by the `Field<T, Object?>` slot, so the generated
    // closure casts it to the field's real type and rebuilds through copyWith
    // (a sealed root dispatches to its concrete leaf). A correctly typed value
    // writes through; a mistyped one raises TypeError.
    String fieldDescriptor(_DescriptorField field, {bool writable = true}) =>
        "Field<$name, Object?>(${dartStringLiteral(field.name)}, "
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
