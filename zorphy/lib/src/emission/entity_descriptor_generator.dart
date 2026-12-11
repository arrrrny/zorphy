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
import 'emission_name_helpers.dart';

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
  });

  /// The whole resolved library graph.
  final PolymorphicIr ir;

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

  /// The `static const <Entity>descriptor` field for every emittable entity,
  /// keyed by `className` (`$Product`) — the shape
  /// [PolymorphicClassEmitter]'s `extraFields` map takes.
  ///
  /// A node whose model already declares a member named `descriptor` moves the
  /// registry to `entityDescriptor` (then `$$descriptor`); a node occupying
  /// every candidate gets no descriptor rather than an uncompilable class.
  Map<String, Field> descriptorFields() {
    final result = <String, Field>{};
    for (final node in ir.nodes.values) {
      if (!_emittable(node)) continue;
      final fieldName = _descriptorFieldName(node);
      if (fieldName == null) continue;
      final name = node.cleanName;
      result[node.className] = Field((f) {
        f.name = fieldName;
        f.static = true;
        f.modifier = FieldModifier.constant;
        // A SCALAR identity keeps `principalKeyField`/`principalKeyOf` in its
        // static type; a composite one deliberately does NOT have them, so a
        // caller that assumes a single key fails to compile instead of reading
        // half an identity (issue #843).
        f.type = referType(_descriptorType(node));
        f.assignment = Code('_${name}Descriptor._()');
      });
    }
    return result;
  }

  /// The top-level `_<Entity>Descriptor` class for every emittable entity, as
  /// specs the composer appends to the library fragment.
  List<Spec> descriptorClasses() {
    final specs = <Spec>[];
    for (final node in ir.nodes.values) {
      if (!_emittable(node)) continue;
      if (_descriptorFieldName(node) == null) continue;
      specs.add(_buildDescriptorClass(node));
    }
    return specs;
  }

  /// The top-level `<Entity>Indexes` class for every emittable entity that
  /// declares at least one index (issue #996), as specs the composer appends
  /// after the descriptor classes.
  ///
  /// Each declared index becomes one `static const ZorphyIndex<Entity>`; the
  /// component `ZorphyField<Entity, Object?>` constants are emitted with
  /// static tear-off helpers, so the whole registry is a compile-time constant
  /// (an inline closure would not be) and `descriptor.indexes` can return
  /// `<Entity>Indexes.all` without allocating.
  List<Spec> indexesClasses() {
    final specs = <Spec>[];
    for (final node in ir.nodes.values) {
      if (!_emittable(node)) continue;
      if (node.indexes.isEmpty) continue;
      if (_descriptorFieldName(node) == null) continue;
      specs.add(_buildIndexesClass(node));
    }
    return specs;
  }

  Class _buildIndexesClass(ZorphyNodeIr node) {
    final name = node.cleanName;
    final byName = {
      for (final field in _visibleFields(node)) field.name: field,
    };
    final computedByName = <String, _DescriptorField>{
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final getter in owner.computedGetters)
          getter.name: _DescriptorField(
            name: getter.name,
            type: concreteTypeName(getter.returnType ?? 'Object?'),
          ),
    };
    // `all` is the registry member; every later candidate yields to it and to
    // each name already claimed (`_` prefixed until free) so a declared index
    // or field can never collide with a helper or the registry.
    final used = <String>{'all', '${name}Indexes'};
    String allocate(String candidate) {
      var current = candidate;
      while (!used.add(current)) {
        current = '_$current';
      }
      return current;
    }

    final indexMembers = <String>[];
    for (final index in node.indexes) {
      indexMembers.add(allocate(_indexIdentifier(index.effectiveName)));
    }
    final componentMembers = <String, String>{};
    final componentHelpers = <String, (String, String)>{};
    for (final index in node.indexes) {
      for (final component in index.fields) {
        componentMembers.putIfAbsent(component, () => allocate(component));
        componentHelpers.putIfAbsent(component, () {
          final pascal = _pascal(component);
          return (allocate('_get$pascal'), allocate('_set$pascal'));
        });
      }
    }

    return Class((c) {
      c
        ..name = '${name}Indexes'
        ..modifier = ClassModifier.final$
        ..abstract = true
        ..docs.add('/// The declared indexes over [$name] (issue #996).')
        ..docs.add('///')
        ..docs.add('/// One `ZorphyIndex` constant per `@ZorphyIndex` on the')
        ..docs.add('/// entity, in declaration order; the descriptor returns')
        ..docs.add('/// [all].');

      for (final entry in componentMembers.entries) {
        final component = entry.key;
        final member = entry.value;
        final stored = byName[component];
        final field = stored ?? computedByName[component];
        if (field == null) {
          throw StateError(
            '$name index names "$component", which is not a visible field; '
            'the resolver reports ZORPHY_E007 before emission',
          );
        }
        final (getter, setter) = componentHelpers[component]!;
        c.fields.add(
          Field((f) {
            f
              ..name = member
              ..static = true
              ..modifier = FieldModifier.constant
              ..type = referType('ZorphyField<$name, Object?>')
              ..assignment = Code(
                'ZorphyField<$name, Object?>('
                'name: ${dartStringLiteral(component)}, '
                'jsonKey: ${dartStringLiteral(component)}, '
                'pointer: ${dartStringLiteral('/$component')}, '
                'get: $getter, set: $setter)',
              );
          }),
        );
        c.methods.add(
          Method((m) {
            m
              ..name = getter
              ..static = true
              ..returns = referType(field.type)
              ..requiredParameters.add(
                Parameter(
                  (p) => p
                    ..name = 'entity'
                    ..type = referType(name),
                ),
              )
              ..lambda = true
              ..body = Code('entity.$component');
          }),
        );
        c.methods.add(
          Method((m) {
            m
              ..name = setter
              ..static = true
              ..returns = referType(name)
              ..requiredParameters.addAll([
                Parameter(
                  (p) => p
                    ..name = 'entity'
                    ..type = referType(name),
                ),
                Parameter(
                  (p) => p
                    ..name = 'value'
                    ..type = referType('Object?'),
                ),
              ])
              ..lambda = true
              ..body = Code(
                stored == null
                    ? 'entity'
                    : _rebuild(node, component, field.type),
              );
          }),
        );
      }

      for (var i = 0; i < node.indexes.length; i++) {
        final index = node.indexes[i];
        final member = indexMembers[i];
        final fields = [
          for (final component in index.fields) componentMembers[component]!,
        ];
        c.fields.add(
          Field((f) {
            f
              ..name = member
              ..static = true
              ..modifier = FieldModifier.constant
              ..type = referType('ZorphyIndex<$name>')
              ..assignment = Code(
                'ZorphyIndex<$name>.define('
                'name: ${dartStringLiteral(index.effectiveName)}, '
                'fields: [${fields.join(', ')}]'
                '${index.unique ? ', unique: true' : ''})',
              );
          }),
        );
      }

      c.fields.add(
        Field((f) {
          f
            ..name = 'all'
            ..static = true
            ..modifier = FieldModifier.constant
            ..type = referType('List<ZorphyIndex<$name>>')
            ..assignment = Code('[${indexMembers.join(', ')}]');
        }),
      );
    });
  }

  /// A Dart member identifier for [raw]: non-alphanumerics split camel words,
  /// and a leading digit or a Dart keyword is prefixed with `_`.
  ///
  /// The keyword guard matters: a declared index name (`@ZorphyIndex(#x,
  /// name: 'class')`) would otherwise emit `static const ZorphyIndex<T> class
  /// = …`, which is invalid Dart and fails in the GENERATED file rather than
  /// at the annotation (issue #996).
  static String _indexIdentifier(String raw) {
    final words = raw
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'index';
    // Camel-case by folding a LIST of words, never by assembling the
    // identifier into a `StringBuffer`: `lib/src/emission/**` is gated
    // zero-`StringBuffer` by `test/audit/source_emitter_stringbuffer_audit_test`
    // (AGENTS.md §3.1), and the emitted bytes are identical either way.
    var identifier = <String>[
      words.first,
      for (final word in words.skip(1))
        '${word[0].toUpperCase()}${word.substring(1)}',
    ].join();
    if (RegExp(r'^[0-9]').hasMatch(identifier) ||
        Keyword.keywords.containsKey(identifier)) {
      identifier = '_$identifier';
    }
    return identifier;
  }

  static String _pascal(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

  /// A node is emittable when it is a non-generic, non-intent entity ROOT — a
  /// standalone entity or a sealed hierarchy root — with a principal key.
  ///
  /// A root's patch is SELF-TYPED: `<Root>Patch implements ZorphyPatch<<Root>>`
  /// and its static `diff` returns `<Root>Patch`, so the descriptor's
  /// `diff`/`applyPatch` type-check at `ZorphyPatch<<Root>>`. A hierarchy LEAF's
  /// patch extends the root patch (`<Leaf>Patch extends <Root>Patch`), so it is
  /// a `ZorphyPatch<<Root>>`, NOT a `ZorphyPatch<<Leaf>>` — a leaf descriptor
  /// could not return one. An abstract intermediate's patch is a typedef with
  /// no reachable static `diff`. Both are excluded; a generic container is
  /// parameterised by the root type it stores anyway. Intents carry no patch.
  bool _emittable(ZorphyNodeIr node) =>
      node.archetype == ArchetypeKind.entity &&
      node.typeParameters.isEmpty &&
      node.superTypes.isEmpty &&
      node.principalKeyFields.isNotEmpty;

  /// The descriptor interface a node's generated class implements.
  ///
  /// [ZorphySingleKeyDescriptor] for the `principalKey: #id` form — it keeps
  /// the scalar accessors — and [ZorphyEntityDescriptor] for a COMPOSITE one,
  /// where those accessors do not exist at all (issue #843).
  String _descriptorInterface(ZorphyNodeIr node) =>
      node.principalKeyFields.length == 1
      ? 'ZorphySingleKeyDescriptor'
      : 'ZorphyCompositeKeyDescriptor';

  /// The descriptor interface a node's generated class implements, type
  /// arguments included.
  ///
  /// A SCALAR identity stays `ZorphySingleKeyDescriptor<Name>`; a composite
  /// one names its generated key record (`ZorphyCompositeKeyDescriptor<Name,
  /// NameKey>`), which is what narrows `decodeKey` to the typed identity
  /// (zorphy#997).
  String _descriptorType(ZorphyNodeIr node) {
    final name = node.cleanName;
    return node.principalKeyFields.length == 1
        ? '${_descriptorInterface(node)}<$name>'
        : '${_descriptorInterface(node)}<$name, ${name}Key>';
  }

  /// The JSON-Pointer expression a key violation reports for [field]: the
  /// `static const String <field>Pointer` the entity class declares when the
  /// allocation names one, else the `'/field'` literal.
  ///
  /// Both spellings are compile-time constants, so the `const FieldViolation(…)`
  /// `validateKey` emits stays const either way (arrrrny/zorphy#802, #803: one
  /// pointer literal per field, and a `$`-bearing name is escaped once, in the
  /// declaration).
  String _pointerOf(
    Map<String, String> pointerConsts,
    String name,
    _DescriptorField field,
  ) {
    final constant = pointerConsts[field.name];
    return constant == null
        ? dartStringLiteral('/${field.name}')
        : '$name.$constant';
  }

  /// The body of the generated `validateKey` (issue #843).
  ///
  /// A component whose declared type is NON-nullable cannot violate — the
  /// constructor already guaranteed it — so no check is emitted for it. That is
  /// not an optimization: an `entity.sellerId == null` test on a non-nullable
  /// getter is an `unnecessary_null_comparison`, which rule 2 of the
  /// constitution turns red under `dart analyze --fatal-infos`. The nullable
  /// component of a composite identity is exactly what this guard exists for.
  String _validateKeyBody(
    String name,
    List<_DescriptorField> keyDescriptors, {
    Map<String, String> pointerConsts = const {},
  }) {
    final checks = <String>[];
    for (final field in keyDescriptors) {
      if (!field.type.endsWith('?')) continue;
      final expected = field.type.substring(0, field.type.length - 1);
      checks.add(
        'if (entity.${field.name} == null) {\n'
        '  violations.add(const FieldViolation('
        'path: ${_pointerOf(pointerConsts, name, field)}, '
        'expected: ${dartStringLiteral(expected)}, '
        "actual: 'null', "
        "code: 'missing_principal_key'));\n"
        '}',
      );
    }
    return 'final violations = <FieldViolation>[];\n'
        '${checks.join('\n')}'
        '${checks.isEmpty ? '' : '\n'}'
        'if (violations.isEmpty) return const BoundaryOk<void>(null);\n'
        'return BoundaryErr<void>(targetType: ${dartStringLiteral(name)}, '
        'violations: List<FieldViolation>.unmodifiable(violations));';
  }

  /// The body of the generated `decodeKey` (zorphy#997).
  ///
  /// The inverse of `encodeKey`: each component is read from the wire map and
  /// checked against its DECLARED type, so a missing or ill-typed component is
  /// a [FieldViolation] at its own pointer instead of a cast error. A nullable
  /// component accepts `null` (absence and `null` are the same wire value); a
  /// non-nullable one reports `missing_principal_key`. The record is built only
  /// after every check passed, so `BoundaryOk` always carries a complete,
  /// well-typed identity.
  String _decodeKeyBody(
    String name,
    List<_DescriptorField> keyDescriptors, {
    Map<String, String> pointerConsts = const {},
  }) {
    // Locals are INDEX-based (`c0`, `c1`, …), never named after the component:
    // a component named `key` would emit `final key = key['key'];`
    // (`referenced_before_declaration`) and one named `violations` would
    // collide with the violations list (`duplicate_definition`), leaving a
    // generated descriptor that does not compile. The JSON pointer and the
    // record labels keep the real field name.
    final lines = <String>['final violations = <FieldViolation>[];'];
    final locals = <String>[];
    for (final (index, field) in keyDescriptors.indexed) {
      final local = 'c$index';
      locals.add(local);
      final component = field.name;
      final type = field.type;
      final nullable = type.endsWith('?');
      final present = nullable ? type.substring(0, type.length - 1) : type;
      lines.add('final $local = key[${dartStringLiteral(component)}];');
      if (nullable) {
        // A nullable component accepts `null` (absence and null are the same
        // wire value), so only a PRESENT, ill-typed value violates — the
        // `== null` test below would be dead code inside an `is! T?` branch.
        lines
          ..add('if ($local != null && $local is! $present) {')
          ..add(
            '  violations.add(FieldViolation('
            'path: ${_pointerOf(pointerConsts, name, field)}, '
            'expected: ${dartStringLiteral(type)}, '
            'actual: $local.runtimeType.toString(), '
            "code: 'invalid_principal_key'));",
          )
          ..add('}');
      } else {
        lines
          ..add('if ($local is! $type) {')
          ..add(
            '  violations.add(FieldViolation('
            'path: ${_pointerOf(pointerConsts, name, field)}, '
            'expected: ${dartStringLiteral(type)}, '
            "actual: $local == null ? 'null' : $local.runtimeType.toString(), "
            "code: $local == null ? 'missing_principal_key' "
            ": 'invalid_principal_key'));",
          )
          ..add('}');
      }
    }
    lines
      ..add('if (violations.isNotEmpty) {')
      ..add(
        '  return BoundaryErr(targetType: ${dartStringLiteral(name)}, '
        'violations: List<FieldViolation>.unmodifiable(violations));',
      )
      ..add('}');
    if (keyDescriptors.length == 1) {
      final field = keyDescriptors.single;
      lines.add('return BoundaryOk(${locals.single} as ${field.type});');
    } else {
      final components = [
        for (final (index, field) in keyDescriptors.indexed)
          '${field.name}: ${locals[index]} as ${field.type}',
      ];
      lines.add('return BoundaryOk((${components.join(', ')}));');
    }
    return lines.join('\n');
  }

  /// The body of the generated canonical key segment — `name^@tag value|`
  /// with BOTH the name and the value length-prefixed, and a tag that keeps a
  /// null component distinct from the literal text it would otherwise share:
  /// `sku: null` and `sku: '~null'` must not collide (null is `~`, any text is
  /// `=`).
  ///
  /// The prefix is what makes the digest unambiguous: without it, components
  /// `('a', 'bc')` and `('ab', 'c')` would encode identically. Nothing here
  /// reads a clock, a random source or [Object.hashCode], so the digest is
  /// reproducible across isolates, runs and machines.
  static const String _keySegmentBody =
      "final text = value == null ? '' : value.toString();\n"
      "final tag = value == null ? '~' : '=';\n"
      r"return '${field.length}:$field^@$tag${text.length}:$text|';";

  /// The node's whole visible payload — own fields first, then each ancestor's,
  /// the first declaration of a name winning (a covariant redeclaration keeps
  /// the leaf's narrowed type). Every entry names a real getter on [node], so
  /// the emitted extractor closures compile.
  List<_DescriptorField> _visibleFields(ZorphyNodeIr node) {
    final seen = <String>{};
    final fields = <_DescriptorField>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (!seen.add(field.name)) continue;
        fields.add(
          _DescriptorField(
            name: field.name,
            type: concreteTypeName(
              field.emitsQuestionMark ? '${field.type}?' : field.type,
            ),
          ),
        );
      }
    }
    return fields;
  }

  /// The static descriptor field name, or `null` when no candidate is free.
  String? _descriptorFieldName(ZorphyNodeIr node) {
    final taken = <String>{
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final field in owner.fields) field.name,
      // A computed getter is an instance member of the class (issue #972), so
      // the static descriptor field may not take its name.
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
        for (final getter in owner.computedGetters) getter.name,
    };
    for (final candidate in const [
      'descriptor',
      'entityDescriptor',
      r'$$descriptor',
    ]) {
      if (!taken.contains(candidate)) return candidate;
    }
    return null;
  }

  /// The body of the generated `diff`.
  ///
  /// A STANDALONE entity's `<Entity>Patch.diff` compares every field, so the
  /// plain delegation already satisfies the contract. A HIERARCHY ROOT's
  /// `<Root>Patch.diff` compares only the root's SHARED fields (its shared
  /// patch applies to any subtype while leaving leaf-only fields intact), so
  /// applying it to `previous` silently drops a leaf-only change or a runtime
  /// subtype replacement — `applyPatch(previous, diff(previous, next))` can
  /// then differ from `next` without any error.
  ///
  /// The composer emits a concrete `<Leaf>Patch` for every concrete leaf, each
  /// extending `<Root>Patch` (hence a `ZorphyPatch<Root>`), whose `diff` covers
  /// the leaf's WHOLE payload including leaf-only fields. Dispatch on the
  /// runtime subtype when both values are the same leaf — that patch reproduces
  /// `next` exactly. A patch rebuilds its target through that target's
  /// `copyWith`, so it can never change the runtime subtype: when the two
  /// values are different leaves (or an unhandled instance), FAIL with an
  /// [ArgumentError] rather than return a patch that silently loses the change.
  Code _diffBody(ZorphyNodeIr node) {
    final name = node.cleanName;
    final leaves = [
      for (final leaf in node.allConcreteLeaves)
        if (leaf.typeParameters.isEmpty) leaf.cleanName,
    ];
    if (leaves.isEmpty) {
      // Standalone entity (or a root with no emittable leaf patch): the
      // root's own patch is the only surface, and it diffs every field.
      return Code('return ${name}Patch.diff(previous, next);');
    }
    final lines = <String>[
      for (final leaf in leaves)
        'if (previous is $leaf && next is $leaf) { '
            'return ${leaf}Patch.diff(previous, next); }',
      "throw ArgumentError.value(next, 'next', '$name.descriptor.diff cannot "
          'represent a change from \${previous.runtimeType} to '
          "\${next.runtimeType}: a patch cannot change the runtime subtype.');",
    ];
    return Code(lines.join('\n'));
  }

  /// The rebuild expression for a write through a descriptor field. A concrete
  /// leaf writes through its own `copyWith`; a sealed hierarchy ROOT has no
  /// `copyWith` of its own, so the write dispatches on the runtime subtype the
  /// same way [JsonPointerEmitter] does — every concrete leaf below the root
  /// carries the root's visible fields.
  String _rebuild(ZorphyNodeIr node, String field, String type) {
    final valueExpr = 'value as $type';
    if (node.isConcreteLeaf) {
      return 'entity.copyWith($field: $valueExpr)';
    }
    final leaves = _concreteLeavesBelow(node);
    if (leaves.isEmpty) return 'entity';
    final arms = [
      for (final leaf in leaves)
        '${leaf.cleanName} _node => '
            '_node.copyWith($field: $valueExpr),',
    ];
    // A non-generic root also admits generic (type-parameterized) leaves that
    // [_concreteLeavesBelow] omits, so the switch is not exhaustive without a
    // fallback; add the no-op arm ONLY when such a subtree was skipped, else it
    // would be an unreachable case on an already-exhaustive switch.
    final fallback = _omitsGenericLeaf(node) ? ' _ => entity' : '';
    return 'switch (entity) { ${arms.join(' ')}$fallback }';
  }

  /// Whether [node]'s subtree contains a generic (type-parameterized) child that
  /// [_concreteLeavesBelow] skips — such a leaf is still a possible runtime
  /// value of a non-generic root, so the rebuild switch needs a fallback arm to
  /// stay exhaustive.
  bool _omitsGenericLeaf(ZorphyNodeIr node) {
    for (final child in node.directSubTypes) {
      if (child.typeParameters.isNotEmpty) return true;
      if (_omitsGenericLeaf(child)) return true;
    }
    return false;
  }

  /// The concrete leaves strictly below [node], depth-first.
  List<ZorphyNodeIr> _concreteLeavesBelow(ZorphyNodeIr node) {
    final out = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      for (final child in current.directSubTypes) {
        if (child.typeParameters.isNotEmpty) continue;
        if (child.isConcreteLeaf) {
          out.add(child);
        } else {
          walk(child);
        }
      }
    }

    walk(node);
    return out;
  }

  Class _buildDescriptorClass(ZorphyNodeIr node) {
    final name = node.cleanName;
    // The pointer constants the ENTITY class declares for this node, keyed by
    // field name (empty when the emitter was driven without an allocation).
    final pointerConsts = pointerConstNames[node.className] ?? const {};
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
        '${writable ? _rebuild(node, field.name, field.type) : 'entity'})';

    final fieldsList = '[${fields.map(fieldDescriptor).join(', ')}]';

    return Class((c) {
      c.name = '_${name}Descriptor';
      c.modifier = ClassModifier.final$;
      c.implements.add(referType(_descriptorType(node)));
      c.docs.add(
        '/// The reflection-free descriptor for [$name] (issue #251).',
      );
      c.constructors.add(
        Constructor((ctor) {
          ctor.name = '_';
          ctor.constant = true;
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'typeName'
            ..type = MethodType.getter
            ..returns = referType('String')
            ..body = Code("return '$name';");
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'schemaVersion'
            ..type = MethodType.getter
            ..returns = referType('int')
            ..body = Code('return ${node.schemaVersion};');
        }),
      );

      final upcasterName = node.migrateWireName;
      final migrateWireBody = upcasterName != null
          ? 'return $upcasterName;'
          : (node.migrateWire ?? migrateWire) != null
          ? 'return migrateWire;'
          : 'return null;';

      c.methods.add(
        Method((m) {
          m
            ..name = 'migrateWire'
            ..type = MethodType.getter
            ..returns = referType(
              'Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?',
            )
            ..body = Code(migrateWireBody);
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'principalKeyFields'
            ..type = MethodType.getter
            ..returns = referType('List<Field<$name, Object?>>')
            ..body = Code(
              'return ['
              '${keyDescriptors.map((field) => fieldDescriptor(field, writable: byName.containsKey(field.name))).join(', ')}'
              '];',
            );
        }),
      );

      if (singleKey) {
        c.methods.add(
          Method((m) {
            m
              ..name = 'principalKeyField'
              ..type = MethodType.getter
              ..returns = referType('Field<$name, Object?>')
              ..body = const Code('return principalKeyFields.single;');
          }),
        );
      }

      c.methods.add(
        Method((m) {
          m
            ..name = 'encodeKey'
            ..returns = referType('Map<String, Object?>')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
            )
            ..body = Code(
              'return <String, Object?>{'
              '${keyFields.map((key) => '${dartStringLiteral(key)}: entity.$key').join(', ')}'
              '};',
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'validateKey'
            ..returns = referType('ZorphyBoundaryResult<void>')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
            )
            ..body = Code(
              _validateKeyBody(
                name,
                keyDescriptors,
                pointerConsts: pointerConsts,
              ),
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'keyDigest'
            ..returns = referType('String')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
            )
            ..body = Code(
              'return ${keyFields.map((key) => "_keySegment(${dartStringLiteral(key)}, entity.$key)").join(' + ')};',
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = '_keySegment'
            ..static = true
            ..returns = referType('String')
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'field'
                  ..type = referType('String'),
              ),
              Parameter(
                (p) => p
                  ..name = 'value'
                  ..type = referType('Object?'),
              ),
            ])
            ..body = const Code(_keySegmentBody);
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'keyComponent'
            ..returns = referType('Object?')
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
              Parameter(
                (p) => p
                  ..name = 'field'
                  ..type = referType('String'),
              ),
            ])
            ..body = Code(
              'switch (field) {\n'
              '${keyFields.map((key) => "  case ${dartStringLiteral(key)}: return entity.$key;").join('\n')}\n'
              '}\n'
              'return null;',
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'decodeKey'
            ..returns = referType(
              singleKey
                  ? 'ZorphyBoundaryResult<${keyDescriptors.single.type}>'
                  : 'ZorphyBoundaryResult<${name}Key>',
            )
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'key'
                  ..type = referType('Map<String, Object?>'),
              ),
            )
            ..body = Code(
              _decodeKeyBody(
                name,
                keyDescriptors,
                pointerConsts: pointerConsts,
              ),
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'fields'
            ..type = MethodType.getter
            ..returns = referType('List<Field<$name, Object?>>')
            ..body = Code('return $fieldsList;');
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'indexes'
            ..type = MethodType.getter
            ..returns = referType('List<ZorphyIndex<$name>>')
            ..body = node.indexes.isEmpty
                ? Code('return const <ZorphyIndex<$name>>[];')
                : Code('return ${name}Indexes.all;');
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'diff'
            ..returns = referType('ZorphyPatch<$name>')
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'previous'
                  ..type = referType(name),
              ),
              Parameter(
                (p) => p
                  ..name = 'next'
                  ..type = referType(name),
              ),
            ])
            ..body = _diffBody(node);
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'applyPatch'
            ..returns = referType(name)
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
              Parameter(
                (p) => p
                  ..name = 'patch'
                  ..type = referType('ZorphyPatch<$name>'),
              ),
            ])
            ..body = Code('return patch.apply(entity);');
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'toWire'
            ..returns = referType('Map<String, Object?>')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'entity'
                  ..type = referType(name),
              ),
            )
            ..body = Code('return entity.toWire();');
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'fromWire'
            ..returns = referType('ZorphyBoundaryResult<$name>')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'raw'
                  ..type = referType('Map<String, Object?>'),
              ),
            )
            ..optionalParameters.add(
              Parameter(
                (p) => p
                  ..name = 'mode'
                  ..named = true
                  ..type = referType('ZorphyWireMode')
                  ..defaultTo = const Code('ZorphyWireMode.tolerant'),
              ),
            )
            // zorphy#892: the descriptor used to decode tolerant-only, so a
            // persistence adapter holding just the descriptor could not reject
            // unknown keys. Forward the caller's policy unchanged; the entity's
            // static fromWire owns the migrateWire-then-validate ordering.
            ..body = Code('return $name.fromWire(raw, mode: mode);');
        }),
      );

      if (singleKey) {
        c.methods.add(
          Method((m) {
            m
              ..name = 'principalKeyOf'
              ..returns = referType('Object')
              ..requiredParameters.add(
                Parameter(
                  (p) => p
                    ..name = 'entity'
                    ..type = referType(name),
                ),
              )
              ..body = Code('return entity.${keyFields.single};');
          }),
        );
      }

      c.methods.add(
        Method((m) {
          m
            ..name = 'fieldByPath'
            ..returns = referType('Field<$name, Object?>?')
            ..requiredParameters.add(
              Parameter(
                (p) => p
                  ..name = 'jsonPointer'
                  ..type = refer('String'),
              ),
            )
            ..body = Code(
              "final name = jsonPointer.startsWith('/') "
              '? jsonPointer.substring(1) : jsonPointer;\n'
              'for (final field in fields) {\n'
              '  if (field.name == name) return field;\n'
              '}\n'
              'return null;',
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'conflictingPaths'
            ..returns = referType('Set<String>')
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'a'
                  ..type = referType('ZorphyPatch<$name>'),
              ),
              Parameter(
                (p) => p
                  ..name = 'b'
                  ..type = referType('ZorphyPatch<$name>'),
              ),
            ])
            ..body = Code(
              'final mine = a.toWire().keys.toSet();\n'
              'final theirs = b.toWire().keys.toSet();\n'
              "return <String>{for (final key in mine.intersection(theirs)) "
              "'/\$key'};",
            );
        }),
      );

      c.methods.add(
        Method((m) {
          m
            ..name = 'composePatches'
            ..returns = referType('ZorphyPatch<$name>')
            ..requiredParameters.addAll([
              Parameter(
                (p) => p
                  ..name = 'base'
                  ..type = referType('ZorphyPatch<$name>'),
              ),
              Parameter(
                (p) => p
                  ..name = 'next'
                  ..type = referType('ZorphyPatch<$name>'),
              ),
            ])
            ..body = Code('return base.compose(next);');
        }),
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
