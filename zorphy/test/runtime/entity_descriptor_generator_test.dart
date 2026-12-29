// Unit tests for the IR-native entity descriptor emitter (issue #251 /
// ZRP-003, mutation-coverage row 39).
//
// Re-authored for issue #535 (review findings on PR #488):
// - finding 1: a sealed root with a generic leaf below an intermediate emits a
//   NON-exhaustive `switch (entity)` unless `_rebuild` adds a wildcard fallback;
//   the test now asserts the wildcard is present (it used to lock in the broken
//   shape with `isNot(contains('Gen _node'))`).
// - finding 2: the registry field is a class-BODY member spliced in through
//   `extraFields`, not a top-level declaration. Asserting it on raw,
//   unformatted top-level output pins spelling (and is invalid Dart — `static`
//   is not a top-level modifier). The registry tests now splice the field into a
//   class and emit with `strict: true`, asserting the real class-body contract.
// - finding 3: the occupied-candidate test now exercises ONE node falling
//   through every candidate, and a node that occupies all candidates gets NO
//   registry field AND no orphan descriptor class (the dead `_CDescriptor` is no
//   longer emitted, so the analyzer stays clean).

import 'dart:io';

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_descriptor_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
  List<String> principalKeyFields = const ['id'],
  List<ZorphyIndexIr> indexes = const [],
  int schemaVersion = 1,
  bool isUnion = false,
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  migrateWire,
  String? migrateWireName,
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: principalKeyFields,
  indexes: indexes,
  schemaVersion: schemaVersion,
  isUnion: isUnion,
  migrateWire: migrateWire,
  migrateWireName: migrateWireName,
  fields: fields,
  typeParameters: typeParameters,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

Map<String, Field> _fields(PolymorphicIr ir) =>
    EntityDescriptorGenerator(ir).descriptorFields();

String _render(PolymorphicIr ir) => ZorphyEmitter().emitSpecs(
  EntityDescriptorGenerator(ir).descriptorClasses(),
);

/// Renders a single registry [Field] the way the composer splices it: INTO a
/// class body (via `extraFields`), emitted with `strict: true` so a malformed
/// fragment throws instead of silently returning raw, unformatted text.
String _renderRegistryField(Field field) => ZorphyEmitter().emitSpecs([
  Class((c) {
    c.name = '_Probe';
    c.fields.add(field);
  }),
], strict: true);

void main() {
  group('EntityDescriptorGenerator', () {
    test(
      'non-roots, non-entities, generics and key-less nodes are skipped',
      () {
        final root = _node(r'$Base', concreteLeaf: false);
        final child = _node(
          r'$Child',
          superTypes: [root],
          fields: [_fld('id', 'String')],
        );
        final ir = _ir([
          _node(r'$SomeIntent', archetype: ArchetypeKind.intent),
          _node(r'$Generic', typeParameters: ['T']),
          child,
          _node(
            r'$Keyless',
            principalKeyFields: const [],
            fields: [_fld('id', 'String')],
          ),
          _node(r'$Plain', fields: [_fld('id', 'String')]),
        ]);
        // `$Base` itself is NOT in the ir — a key-carrying entity root without
        // type parameters or super types IS emittable.
        expect(_fields(ir).keys, [r'$Plain']);
        expect(EntityDescriptorGenerator(ir).descriptorClasses(), hasLength(1));
      },
    );

    test('the registry field is a static const typed by the clean name, keyed '
        'by the raw className', () {
      final product = _node(
        r'$Product',
        fields: [_fld('id', 'String'), _fld('name', 'String')],
      );
      final registry = _fields(_ir([product]));
      expect(registry.keys, [r'$Product']);
      // Finding 2: assert the field as a real class-body member, strict. With
      // real formatting the declaration wraps at 80 columns, so assert the
      // class-body contract (the typed static const + its initializer) rather
      // than a single-line spelling the formatter never produces.
      final rendered = _renderRegistryField(registry[r'$Product']!);
      expect(
        rendered,
        contains('static const ZorphySingleKeyDescriptor<Product>'),
      );
      expect(rendered, contains('descriptor ='));
      expect(rendered, contains('_ProductDescriptor._();'));
    });

    test('one node falls through every occupied candidate name in order', () {
      // Finding 3(1): a SINGLE node whose `descriptor` and `entityDescriptor`
      // are both taken falls through to `$$descriptor` — exercising the
      // candidate walk the old three-node fixture only pretended to.
      final node = _node(
        r'$B',
        fields: [
          _fld('descriptor', 'int'),
          _fld('entityDescriptor', 'int'),
          _fld('id', 'String'),
        ],
      );
      final registry = _fields(_ir([node]));
      expect(registry[r'$B'], isNotNull);
      final renderedB = _renderRegistryField(registry[r'$B']!);
      expect(renderedB, contains('static const ZorphySingleKeyDescriptor<B>'));
      expect(renderedB, contains(r'$$descriptor ='));

      // A node with `descriptor` free takes the first candidate.
      final first = _node(
        r'$A',
        fields: [_fld('descriptor', 'int'), _fld('id', 'String')],
      );
      final renderedA = _renderRegistryField(_fields(_ir([first]))[r'$A']!);
      expect(renderedA, contains('static const ZorphySingleKeyDescriptor<A>'));
      expect(renderedA, contains('entityDescriptor ='));
    });

    test('a node occupying every candidate gets no field and no orphan class', () {
      // Finding 3(2): when `_descriptorFieldName` returns null the node has no
      // owning registry field, so emitting `_CDescriptor` would be unreachable
      // dead code (`unused_element`). The generator now skips the class too.
      final third = _node(
        r'$C',
        fields: [
          _fld('descriptor', 'int'),
          _fld('entityDescriptor', 'int'),
          _fld(r'$$descriptor', 'int'),
          _fld('id', 'String'),
        ],
      );
      final registry = _fields(_ir([third]));
      expect(registry.containsKey(r'$C'), isFalse);
      expect(
        _render(_ir([third])),
        isNot(contains('final class _CDescriptor')),
      );
    });

    test('the class skeleton is a final private-const holder', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      // The implements clause carries the #1274 capability interfaces too, so
      // dart_style wraps it: assert on a whitespace-collapsed view.
      expect(
        code.replaceAll(RegExp(r'\s+'), ' '),
        contains(
          'final class _ProductDescriptor implements '
          'ZorphySingleKeyDescriptor<Product>, '
          'ZorphyPatchWireDecodable<Product>, '
          'ZorphyKeyMapDigestible<Product>, '
          'ZorphySingleKeyDigestible<Product> {',
        ),
      );
      expect(code, contains('const _ProductDescriptor._();'));
      expect(code, contains('String get typeName'));
      expect(code, contains("return 'Product';"));
      expect(
        code,
        contains('reflection-free descriptor for [Product] (issue #251)'),
      );
    });

    test('the principal key write bridge casts to the declared type', () {
      final product = _node(
        r'$Product',
        fields: [_fld('id', 'String'), _fld('note', 'String', nullable: true)],
      );
      final code = _render(_ir([product]));
      expect(code, contains('Field<Product, Object?>('));
      expect(code, contains('(entity) => entity.id'));
      expect(
        code,
        contains('(entity, value) => entity.copyWith(id: value as String)'),
      );
    });

    test('payload fields keep nullability and drop the \$ marker in casts', () {
      final product = _node(
        r'$Product',
        fields: [
          _fld('id', 'String'),
          _fld('note', 'String', nullable: true),
          _fld('tier', r'$Tier'),
        ],
      );
      final code = _render(_ir([product]));
      expect(
        code,
        contains('(entity, value) => entity.copyWith(note: value as String?)'),
      );
      expect(
        code,
        contains('(entity, value) => entity.copyWith(tier: value as Tier)'),
      );
    });

    test('a standalone entity diffs through its own patch', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      expect(
        _render(_ir([product])),
        contains('return ProductPatch.diff(previous, next);'),
      );
    });

    test('a hierarchy root dispatches diff per runtime leaf and refuses '
        'cross-leaf changes', () {
      final click = _node(r'$Click', fields: [_fld('id', 'String')]);
      final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
      final root = _node(
        r'$Event',
        concreteLeaf: false,
        directSubTypes: [click, hover],
        allConcreteLeaves: [click, hover],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('if (previous is Click && next is Click) {'));
      expect(code, contains('return ClickPatch.diff(previous, next);'));
      expect(code, contains('if (previous is Hover && next is Hover) {'));
      expect(code, contains('return HoverPatch.diff(previous, next);'));
      expect(code, contains('throw ArgumentError.value('));
      expect(code, contains(r"'next',"));
      expect(code, contains('Event.descriptor.diff cannot represent'));
      expect(code, contains(r'from ${previous.runtimeType}'));
      expect(code, contains('a patch cannot change the runtime subtype.'));
    });

    test('generic leaves take no diff arm — an all-generic root gets no '
        'descriptor (no unemitted patch)', () {
      final leaf = _node(
        r'$Data',
        typeParameters: ['T'],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Slice',
        concreteLeaf: false,
        directSubTypes: [leaf],
        allConcreteLeaves: [leaf],
        fields: [_fld('id', 'String')],
      );
      final ir = _ir([root]);
      // The patch walk prunes generic children, so an all-generic root emits
      // no SlicePatch; the descriptor must not be emitted either — it would
      // reference a patch that was never emitted (issue #1383 / review finding
      // #1391; see entity_descriptor_generator/type_helpers_test.dart).
      expect(_fields(ir), isEmpty);
      expect(_render(ir), isEmpty);
    });

    test('a sealed root rebuilds through a switch over concrete leaves below '
        'intermediates, with a wildcard for the pruned generic leaf', () {
      // Finding 1: `Gen` is a generic leaf pruned from the switch arms, so the
      // switch over the sealed root `Hub` is non-exhaustive without a wildcard.
      // The emitter must add `_ => entity` so the generated code analyzes clean.
      final inner = _node(r'$Inner', fields: [_fld('id', 'String')]);
      final generic = _node(
        r'$Gen',
        typeParameters: ['T'],
        fields: [_fld('id', 'String')],
      );
      final subs = <ZorphyNodeIr>[inner, generic];
      final stage = _node(r'$Stage', concreteLeaf: false, directSubTypes: subs);
      final root = _node(
        r'$Hub',
        concreteLeaf: false,
        directSubTypes: [stage],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('switch (entity) {'));
      expect(
        code,
        contains('Inner _node => _node.copyWith(id: value as String)'),
      );
      // The generic leaf and the intermediate take no arm of their own ...
      expect(code, isNot(contains('Gen _node')));
      expect(code, isNot(contains('Stage _node')));
      // ... but the pruned generic leaf is covered by the wildcard fallback.
      expect(code, contains('_ => entity'));
    });

    test('a generic-free sealed root omits the wildcard arm', () {
      // Negative side of finding 1/2: when every runtime subtype below the root
      // is a non-generic concrete leaf, the switch arms already cover them all,
      // so an `_ => entity` wildcard would be unreachable (`unreachable_switch_case`
      // fails `--fatal-infos` CI). The merged `_leavesBelow` walk must report no
      // pruned generic leaf and the rebuild must stay wildcard-free.
      final click = _node(r'$Click', fields: [_fld('id', 'String')]);
      final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
      final root = _node(
        r'$UiEvent',
        concreteLeaf: false,
        directSubTypes: [click, hover],
        allConcreteLeaves: [click, hover],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('switch (entity) {'));
      expect(
        code,
        contains('Click _node => _node.copyWith(id: value as String)'),
      );
      expect(
        code,
        contains('Hover _node => _node.copyWith(id: value as String)'),
      );
      expect(code, isNot(contains('_ => entity')));
    });

    test(
      'a root with no emittable leaf gets no descriptor (no unemitted patch)',
      () {
        final leaf = _node(
          r'$Only',
          typeParameters: ['T'],
          fields: [_fld('id', 'String')],
        );
        final root = _node(
          r'$Vault',
          concreteLeaf: false,
          directSubTypes: [leaf],
          fields: [_fld('id', 'String')],
        );
        final ir = _ir([root]);
        expect(_fields(ir), isEmpty);
        expect(_render(ir), isEmpty);
      },
    );

    test('the descriptor exposes schemaVersion and migrateWire', () {
      // Bound name (migrateWireName): the getter returns a BOUND reference.
      final named = _node(
        r'$Named',
        fields: [_fld('id', 'String')],
        schemaVersion: 2,
        migrateWireName: 'upcastProduct',
      );
      final namedCode = _render(_ir([named]));
      expect(namedCode, contains('int get schemaVersion'));
      expect(namedCode, contains('return 2;'));
      expect(namedCode, contains('get migrateWire'));
      expect(namedCode, contains('return upcastProduct;'));

      // issue #1450: a migrateWire function with no resolvable name must NOT
      // emit an unbound bare `migrateWire` identifier — the getter yields null
      // instead (the deprecated tear-off form, express via migrateWireName).
      final fn = _node(
        r'$Fn',
        fields: [_fld('id', 'String')],
        migrateWire: (raw, fromVersion) => raw,
      );
      final fnCode = _render(_ir([fn]));
      expect(fnCode, contains('get migrateWire'));
      expect(fnCode, isNot(contains('return migrateWire;')));

      final defaultProduct = _node(
        r'$DefaultProduct',
        fields: [_fld('id', 'String')],
      );
      final defaultCode = _render(_ir([defaultProduct]));
      expect(defaultCode, contains('int get schemaVersion'));
      expect(defaultCode, contains('return 1;'));
      expect(defaultCode, contains('get migrateWire'));
      expect(defaultCode, contains('return null;'));
    });

    test('the wire seams delegate to the generated static surface', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      expect(code, contains('return patch.apply(entity);'));
      expect(code, contains('return entity.toWire();'));
      expect(code, contains('return Product.fromWire(raw, mode: mode);'));
      expect(code, contains('return base.compose(next);'));
      expect(code, contains('return entity.id;'));
    });

    test('fromWire forwards the wire mode to the static decoder', () {
      // arrrrny/zorphy#892: the descriptor seam used to decode tolerant-only,
      // so a persistence adapter holding just the descriptor could not reject
      // unknown keys on a stored row even though the entity's static fromWire
      // accepts `mode: ZorphyWireMode.strict`. The seam now carries the mode
      // (tolerant default, the transport behaviour) and forwards it unchanged.
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      expect(code, contains('ZorphyWireMode mode = ZorphyWireMode.tolerant'));
      expect(code, contains('return Product.fromWire(raw, mode: mode);'));
    });

    test('fieldByPath routes through the resolver and conflictingPaths '
        'delegates (issue #1450)', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      // Fixed: fieldByPath delegates to the tokenized resolver (canonicalizes
      // a missing leading slash); conflictingPaths delegates to the algebra
      // (token-boundary changed-path intersection), not toWire() keys.
      expect(code, contains('_descriptorByPointer(jsonPointer)'));
      expect(code, isNot(contains("jsonPointer.startsWith('/')")));
      expect(code, contains('a.conflictingPaths(b)'));
      expect(code, isNot(contains('toWire().keys')));
    });

    test('principalKeyOf is emitted for a scalar identity only', () {
      // Mutation ratchet (#1109): flipping `if (singleKey)` in
      // sections_b.dart survived the suite because `return entity.id;` is
      // also emitted by another method. Pin the method itself: present for
      // one key, absent for a composite identity (whose `.single` would
      // also throw during emission).
      final single = _node(r'$Product', fields: [_fld('id', 'String')]);
      final singleCode = _render(_ir([single]));
      expect(singleCode, contains('Object principalKeyOf(Product entity)'));
      expect(singleCode, contains('return entity.id;'));

      final composite = _node(
        r'$CatalogItem',
        principalKeyFields: ['sellerId', 'sku'],
        fields: [_fld('sellerId', 'String'), _fld('sku', 'String')],
      );
      expect(_render(_ir([composite])), isNot(contains('principalKeyOf')));
    });

    test('an index name camel-cases on every non-alphanumeric run', () {
      // Mutation ratchet (#1109): the four character-class mutants of
      // `_indexIdentifier`'s split regex survived because no runtime test
      // reached it. `a+b-c` splits on both `+` and `-`.
      final listing = _node(
        r'$Listing',
        fields: [_fld('id', 'String')],
        indexes: const [
          ZorphyIndexIr(name: 'a+b-c', fields: ['id']),
        ],
      );
      final code = ZorphyEmitter().emitSpecs(
        EntityDescriptorGenerator(_ir([listing])).indexesClasses(),
      );
      expect(code, contains('static const ZorphyIndex<Listing> aBC ='));
    });

    test('every emittable entity gets a class and a registry entry', () {
      final a = _node(r'$Alpha', fields: [_fld('id', 'String')]);
      final b = _node(r'$Beta', fields: [_fld('id', 'String')]);
      final ir = _ir([a, b]);
      expect(_fields(ir).keys, [r'$Alpha', r'$Beta']);
      final code = _render(ir);
      expect(code, contains('final class _AlphaDescriptor'));
      expect(code, contains('final class _BetaDescriptor'));
    });

    group('@ZorphyValue', () {
      // arrrrny/zorphy#1167: a @ZorphyValue node used to get no descriptor at
      // all, so a descriptor-driven type registry silently lost it. The value
      // family gets the shared, identity-free descriptor surface (fields +
      // wire codec) instead of the entity one, which is keyed and patched.
      ZorphyNodeIr value(
        String className, {
        List<ZorphyFieldIr> fields = const [],
        bool concreteLeaf = true,
        List<ZorphyNodeIr> superTypes = const [],
        List<ZorphyNodeIr> directSubTypes = const [],
        List<ZorphyNodeIr> allConcreteLeaves = const [],
        List<String> typeParameters = const [],
        bool isUnion = false,
      }) => _node(
        className,
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
        fields: fields,
        concreteLeaf: concreteLeaf,
        superTypes: superTypes,
        directSubTypes: directSubTypes,
        allConcreteLeaves: allConcreteLeaves,
        typeParameters: typeParameters,
        isUnion: isUnion,
      );

      test(
        'a value node emits a value descriptor registry field and class',
        () {
          final greeting = value(
            r'$Greeting',
            fields: [_fld('message', 'String')],
          );
          final registry = _fields(_ir([greeting]));
          expect(registry.keys, [r'$Greeting']);
          final rendered = _renderRegistryField(registry[r'$Greeting']!);
          expect(
            rendered,
            contains('static const ZorphyValueDescriptor<Greeting>'),
          );
          expect(rendered, contains('_GreetingDescriptor._();'));

          final code = _render(_ir([greeting]));
          expect(
            code,
            contains(
              'final class _GreetingDescriptor implements '
              'ZorphyValueDescriptor<Greeting> {',
            ),
          );
          expect(code, contains('const _GreetingDescriptor._();'));
          expect(code, contains("return 'Greeting';"));
          expect(code, contains('return entity.toWire();'));
          expect(code, contains('return Greeting.fromWire(raw, mode: mode);'));
          expect(
            code,
            contains(
              '(entity, value) => entity.copyWith(message: value as String)',
            ),
          );
          expect(code, contains('_descriptorByPointer'));
        },
      );

      test('the value descriptor carries no identity or patch surface', () {
        final greeting = value(
          r'$Greeting',
          fields: [_fld('message', 'String')],
        );
        final code = _render(_ir([greeting]));
        for (final member in const [
          'principalKeyFields',
          'principalKeyField',
          'principalKeyOf',
          'encodeKey',
          'decodeKey',
          'validateKey',
          'keyDigest',
          'keyComponent',
          'applyPatch',
          'conflictingPaths',
          'composePatches',
          'schemaVersion',
          'migrateWire',
          'indexes',
        ]) {
          expect(
            code,
            isNot(contains(member)),
            reason:
                '$member belongs to the entity descriptor, not the value one',
          );
        }
        expect(code, isNot(contains('diff(')));
      });

      test('every non-generic node of a value hierarchy gets a descriptor', () {
        final leaf = value(r'$Circle', fields: [_fld('radius', 'double')]);
        final intermediate = value(
          r'$Polygon',
          concreteLeaf: false,
          directSubTypes: [leaf],
          allConcreteLeaves: [leaf],
          fields: [_fld('sides', 'int')],
        );
        final root = value(
          r'$Shape',
          concreteLeaf: false,
          directSubTypes: [intermediate],
          allConcreteLeaves: [leaf],
          fields: [_fld('area', 'double')],
        );
        final irLikeLeaf = leaf.copyWith(superTypes: [intermediate]);
        final irLikeIntermediate = intermediate.copyWith(
          superTypes: [root],
          directSubTypes: [irLikeLeaf],
        );
        final irLikeRoot = root.copyWith(directSubTypes: [irLikeIntermediate]);
        final ir = _ir([irLikeRoot, irLikeIntermediate, irLikeLeaf]);

        expect(
          _fields(ir).keys,
          unorderedEquals([r'$Shape', r'$Polygon', r'$Circle']),
        );
        final code = _render(ir);
        expect(
          code,
          contains(
            'final class _ShapeDescriptor implements '
            'ZorphyValueDescriptor<Shape> {',
          ),
        );
        expect(
          code,
          contains(
            'final class _PolygonDescriptor implements '
            'ZorphyValueDescriptor<Polygon> {',
          ),
        );
        expect(
          code,
          contains(
            'final class _CircleDescriptor implements '
            'ZorphyValueDescriptor<Circle> {',
          ),
        );
        // A sealed root has no copyWith of its own: its field write bridges
        // dispatch over the concrete leaves, exactly like the entity one.
        expect(code, contains('switch (entity) {'));
        expect(
          code,
          contains('Circle _node => _node.copyWith(area: value as double)'),
        );
        expect(code, contains('return Shape.fromWire(raw, mode: mode);'));
        expect(code, contains('return Circle.fromWire(raw, mode: mode);'));
      });

      test('a union root gets no value descriptor', () {
        // `@ZorphyUnion` lowers to the value archetype but implements
        // ZorphyUnionBase, not ZorphyValueBase, so a
        // `ZorphyValueDescriptor<AsyncStatus>` would not type-check.
        final union = value(r'$AsyncStatus', isUnion: true);
        expect(_fields(_ir([union])), isEmpty);
        expect(
          _render(_ir([union])),
          isNot(contains('_AsyncStatusDescriptor')),
        );
      });

      test('a generic value node is skipped', () {
        final generic = value(
          r'$Box',
          typeParameters: ['T'],
          fields: [_fld('value', 'T')],
        );
        expect(_fields(_ir([generic])), isEmpty);
      });

      test('a value node below a generic ancestor is skipped', () {
        // The second guard of `_emittable`: a NON-generic leaf under a
        // generic ancestor is still unemittable, because the descriptor's
        // zero-argument `fromWire` cannot supply the re-declared decoders.
        final genericRoot = value(r'$Box', typeParameters: ['T']);
        final leaf = value(r'$Item', superTypes: [genericRoot]);
        expect(_fields(_ir([genericRoot, leaf])), isEmpty);
      });

      test('a value root above a generic leaf is skipped', () {
        // A generic leaf is omitted from the rebuild switch (its type
        // parameters are not nameable in the descriptor), so admitting its
        // root would let a field write silently return the unchanged entity.
        // Admission rejects the whole subtree instead.
        final genericLeaf = value(r'$Leaf', typeParameters: ['T']);
        final root = value(
          r'$Root',
          concreteLeaf: false,
          directSubTypes: [genericLeaf],
          allConcreteLeaves: [genericLeaf],
        );
        final irLikeLeaf = genericLeaf.copyWith(superTypes: [root]);
        final irLikeRoot = root.copyWith(directSubTypes: [irLikeLeaf]);
        final ir = _ir([irLikeRoot, irLikeLeaf]);

        expect(_fields(ir), isEmpty);
        expect(_render(ir), isNot(contains('_RootDescriptor')));
      });

      test('a value field occupying `descriptor` moves the registry to '
          '`valueDescriptor`', () {
        final node = value(r'$V', fields: [_fld('descriptor', 'int')]);
        final rendered = _renderRegistryField(_fields(_ir([node]))[r'$V']!);
        expect(rendered, contains('static const ZorphyValueDescriptor<V>'));
        expect(rendered, contains('valueDescriptor ='));
      });
    });
  });

  test('a nested fieldByPath slash pointer resolves (PR #1509 review)', () {
    final probeParent = Directory('test/.issue_1509_$pid')
      ..createSync(recursive: true);
    final probe = probeParent.createTempSync('issue_1509_').absolute;
    addTearDown(() {
      final rootDir = probe.parent;
      if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
    });

    final annotationRoot = Directory.current.parent.uri
        .resolve('zorphy_annotation/')
        .toFilePath();
    final zorphyRoot = Directory.current.uri.toFilePath();

    File('${probe.path}/pubspec.yaml').writeAsStringSync(
      'name: nested_pointer_probe\n'
      'environment:\n'
      '  sdk: ">=3.13.0 <4.0.0"\n'
      'dependencies:\n'
      '  zorphy_annotation:\n'
      '    path: $annotationRoot\n'
      'dev_dependencies:\n'
      '  zorphy:\n'
      '    path: $zorphyRoot\n'
      '  build: ">=4.0.4 <6.0.0"\n'
      '  build_runner: ^2.17.2\n',
    );
    File('${probe.path}/pubspec_overrides.yaml').writeAsStringSync(
      'dependency_overrides:\n'
      '  zorphy_annotation:\n'
      '    path: $annotationRoot\n',
    );
    File('${probe.path}/build.yaml').writeAsStringSync(
      'targets:\n'
      '  \$default:\n'
      '    builders:\n'
      '      zorphy:zorphy:\n'
      '        enabled: true\n'
      '        generate_for:\n'
      '          - lib/**\n',
    );
    Directory('${probe.path}/lib').createSync();
    Directory('${probe.path}/bin').createSync();
    File('${probe.path}/lib/model.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n"
      "part 'model.zorphy.dart';\n\n"
      '@ZorphyEntity(principalKey: #id)\n'
      'abstract class \$Order {\n'
      '  String get id;\n\n'
      "  @ZorphyField(wireName: 'shipWire')\n"
      '  \$Address get shipping;\n'
      '}\n\n'
      '@ZorphyEntity(principalKey: #id)\n'
      'abstract class \$Address {\n'
      '  String get id;\n'
      '  String get city;\n'
      '}\n',
    );
    File('${probe.path}/bin/main.dart').writeAsStringSync('''
import 'dart:io';

import 'package:nested_pointer_probe/model.dart';

void main() {
  final order = Order.fromTrusted(
    id: 'o1',
    shipping: Address.fromTrusted(id: 'a1', city: 'Springfield'),
  );

  final dartField = Order.descriptor.fieldByPath('/shipping/city');
  if (dartField == null) {
    print('FAIL: fieldByPath(/shipping/city) returned null');
    exit(1);
  }
  if (dartField.name != 'city') {
    print('FAIL: fieldByPath(/shipping/city) resolved to "\${dartField.name}"');
    exit(1);
  }
  if (dartField.getValue!(order) != 'Springfield') {
    print('FAIL: nested city was "\${dartField.getValue!(order)}"');
    exit(1);
  }

  final wireField = Order.descriptor.fieldByPath('/shipWire/city');
  if (wireField == null) {
    print('FAIL: fieldByPath(/shipWire/city) returned null');
    exit(1);
  }
  if (wireField.getValue!(order) != 'Springfield') {
    print('FAIL: wire nested city was "\${wireField.getValue!(order)}"');
    exit(1);
  }

  print('NESTED SLASH POINTER RESOLVES: OK');
}
''');

    final pubGet = Process.runSync('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: probe.path);
    expect(
      pubGet.exitCode,
      0,
      reason: 'dart pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}',
    );

    final build = Process.runSync('dart', [
      'run',
      'build_runner',
      'build',
      '--delete-conflicting-outputs',
    ], workingDirectory: probe.path);
    expect(
      build.exitCode,
      0,
      reason: 'build_runner failed:\n${build.stdout}\n${build.stderr}',
    );

    final run = Process.runSync('dart', [
      'run',
      'bin/main.dart',
    ], workingDirectory: probe.path);
    expect(
      run.exitCode,
      0,
      reason: 'nested pointer resolution failed:\n${run.stdout}\n${run.stderr}',
    );
    expect(
      run.stdout.toString(),
      contains('NESTED SLASH POINTER RESOLVES: OK'),
    );
  });
}
