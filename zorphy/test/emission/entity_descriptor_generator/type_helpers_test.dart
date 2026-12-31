// Paired test for
// zorphy/lib/src/emission/entity_descriptor_generator/type_helpers.dart: the
// emittability rules per archetype, the descriptor interface each family
// narrows to, and the JSON-pointer constant a key violation reads.
//
// Review finding on arrrrny/zorphy#1168: a changed generator part must carry
// its mirrored asserting test (AGENTS.md §3.9), and the combined descriptor
// test is not a substitute for the pair.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_descriptor_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyUserMemberIr> computedGetters = const [],
  List<ZorphyUserMemberIr> userMembers = const [],
  List<String> principalKeyFields = const ['id'],
  bool isUnion = false,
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
  fields: fields,
  computedGetters: computedGetters,
  userMembers: userMembers,
  typeParameters: typeParameters,
  isUnion: isUnion,
);

ZorphyNodeIr _value(
  String className, {
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  bool isUnion = false,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyUserMemberIr> computedGetters = const [],
  List<ZorphyUserMemberIr> userMembers = const [],
}) => _node(
  className,
  archetype: ArchetypeKind.value,
  concreteLeaf: concreteLeaf,
  typeParameters: typeParameters,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  principalKeyFields: const [],
  isUnion: isUnion,
  fields: fields,
  computedGetters: computedGetters,
  userMembers: userMembers,
);

ZorphyUserMemberIr _member(
  String name, {
  required String returnType,
  required String bodySource,
  bool isFactory = false,
}) => ZorphyUserMemberIr(
  name: name,
  isFactory: isFactory,
  returnType: returnType,
  typeParameters: const [],
  parameters: const [],
  bodySource: bodySource,
  bodyIsLambda: true,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

Map<String, Field> _fields(PolymorphicIr ir) =>
    EntityDescriptorGenerator(ir).descriptorFields();

String _render(
  PolymorphicIr ir, {
  Map<String, Map<String, String>> pointerConstNames = const {},
}) => ZorphyEmitter().emitSpecs(
  EntityDescriptorGenerator(
    ir,
    pointerConstNames: pointerConstNames,
  ).descriptorClasses(),
);

void main() {
  group('EntityDescriptorGenerator._emittable', () {
    test('an entity root with a principal key is described', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      expect(_fields(_ir([product])).keys, [r'$Product']);
    });

    test('a hierarchy leaf below its root is not described', () {
      // A leaf's patch extends the root patch, so it is a
      // `ZorphyPatch<Root>` and never a `ZorphyPatch<Leaf>`. Wire BOTH links
      // (root.directSubTypes and leaf.superTypes) through mutable lists
      // populated after construction: the new `_hasLocalPatch` gate reads the
      // root's patch-walk leaf set via directSubTypes, so the fixture must be a
      // real two-node hierarchy, not just a superType back-reference.
      final leafRefs = <ZorphyNodeIr>[];
      final rootRefs = <ZorphyNodeIr>[];
      final leaf = _node(
        r'$Child',
        superTypes: rootRefs,
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Base',
        concreteLeaf: false,
        directSubTypes: leafRefs,
      );
      rootRefs.add(root);
      leafRefs.add(leaf);
      expect(_fields(_ir([root, leaf])).keys, [r'$Base']);
    });

    test('a hierarchy root with a local leaf is described when filtered', () {
      final leafRefs = <ZorphyNodeIr>[];
      final rootRefs = <ZorphyNodeIr>[];
      final leaf = _node(
        r'$Child',
        superTypes: rootRefs,
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Base',
        concreteLeaf: false,
        directSubTypes: leafRefs,
      );
      rootRefs.add(root);
      leafRefs.add(leaf);
      final fields = EntityDescriptorGenerator(
        _ir([root, leaf]),
        localQualNames: {r'test.dart#$Child'},
      ).descriptorFields();
      expect(fields.keys, [r'$Base']);
    });

    test('a hierarchy root whose leaf is foreign is not described', () {
      final leafRefs = <ZorphyNodeIr>[];
      final rootRefs = <ZorphyNodeIr>[];
      final leaf = _node(
        r'$Child',
        superTypes: rootRefs,
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Base',
        concreteLeaf: false,
        directSubTypes: leafRefs,
      );
      rootRefs.add(root);
      leafRefs.add(leaf);
      final fields = EntityDescriptorGenerator(
        _ir([root, leaf]),
        localQualNames: {r'test.dart#$Other'},
      ).descriptorFields();
      expect(fields, isEmpty);
    });

    test('a root whose only leaf is under a generic node is not described', () {
      // `_hasLocalPatch` gates on `_concreteLeavesBelow(node)` (the patch-walk
      // leaf set, which prunes generic children), so a root whose only concrete
      // leaf sits under a generic node gets no patch and must not be described
      // — its descriptor would reference a patch that was never emitted
      // (review finding #1391). Pre-fix this was described (single-library
      // returned true unconditionally).
      final genericLeaf = _node(
        r'$GL',
        typeParameters: ['T'],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [genericLeaf],
      );
      expect(_fields(_ir([root])).isNotEmpty, isFalse);
    });

    test('an entity root without a principal key is not described', () {
      final keyless = _node(
        r'$Keyless',
        principalKeyFields: const [],
        fields: [_fld('id', 'String')],
      );
      expect(_fields(_ir([keyless])), isEmpty);
    });

    test('a generic entity node is not described', () {
      final generic = _node(
        r'$Box',
        typeParameters: ['T'],
        fields: [_fld('id', 'String')],
      );
      expect(_fields(_ir([generic])), isEmpty);
    });

    test('a non-entity, non-value archetype is not described', () {
      final intent = _node(r'$SomeIntent', archetype: ArchetypeKind.intent);
      expect(_fields(_ir([intent])), isEmpty);
    });

    test('a union root and its variants are described as values', () {
      // #1700: a @ZorphyUnion root and its variants are non-generic value
      // nodes, so each carries the static ZorphyValueDescriptor — the
      // `!node.isUnion` exclusion was dropped in _emittable
      // (type_helpers.dart). Runtime counterpart:
      // test/runtime/entity_descriptor_generator_test.dart.
      final variantA = _value(r'$Idle', fields: [_fld('since', 'String')]);
      final variantB = _value(r'$Busy', fields: [_fld('since', 'String')]);
      final root = _value(
        r'$AsyncStatus',
        concreteLeaf: false,
        directSubTypes: [variantA, variantB],
        allConcreteLeaves: [variantA, variantB],
        isUnion: true,
      );
      final irLikeA = variantA.copyWith(superTypes: [root], isUnion: true);
      final irLikeB = variantB.copyWith(superTypes: [root], isUnion: true);
      final irLikeRoot = root.copyWith(directSubTypes: [irLikeA, irLikeB]);
      expect(
        _fields(_ir([irLikeRoot, irLikeA, irLikeB])).keys,
        unorderedEquals([r'$AsyncStatus', r'$Idle', r'$Busy']),
      );
    });

    test('a forwarded static member never steals the descriptor field name (review #1702)', () {
      // #1702: a union root with a computed `descriptor` getter and a static
      // `valueDescriptor()` must not let the static descriptor field collide
      // with either — the allocator skips both and falls back to `$$descriptor`.
      // Without the fix the field is named `valueDescriptor` and the generated
      // part declares it twice (does not compile).
      final variantA = _value(r'$Idle', fields: [_fld('since', 'String')]);
      final variantB = _value(r'$Busy', fields: [_fld('since', 'String')]);
      final root = _value(
        r'$Status',
        concreteLeaf: false,
        directSubTypes: [variantA, variantB],
        allConcreteLeaves: [variantA, variantB],
        isUnion: true,
        computedGetters: [
          _member('descriptor', returnType: 'String', bodySource: "'label'"),
        ],
        userMembers: [
          _member('valueDescriptor', returnType: 'int', bodySource: '0'),
        ],
      );
      final irLikeA = variantA.copyWith(superTypes: [root], isUnion: true);
      final irLikeB = variantB.copyWith(superTypes: [root], isUnion: true);
      final irLikeRoot = root.copyWith(directSubTypes: [irLikeA, irLikeB]);
      expect(
        _fields(_ir([irLikeRoot, irLikeA, irLikeB]))[r'$Status']?.name,
        r'$$descriptor',
      );
    });

    test('a value node below a generic ancestor is not described', () {
      final genericRoot = _value(r'$Box', typeParameters: ['T']);
      final leaf = _value(r'$Item', superTypes: [genericRoot]);
      expect(_fields(_ir([genericRoot, leaf])), isEmpty);
    });

    test('a value node above a generic descendant is not described', () {
      // The rebuild switch omits a generic leaf, so a write on one would
      // silently return the unchanged entity; admission rejects the subtree.
      final genericLeaf = _value(r'$Leaf', typeParameters: ['T']);
      final root = _value(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [genericLeaf],
        allConcreteLeaves: [genericLeaf],
      );
      final irLikeLeaf = genericLeaf.copyWith(superTypes: [root]);
      final irLikeRoot = root.copyWith(directSubTypes: [irLikeLeaf]);
      expect(_fields(_ir([irLikeRoot, irLikeLeaf])), isEmpty);
    });
  });

  group('EntityDescriptorGenerator._descriptorType', () {
    test('a scalar identity stays on the single-key interface', () {
      final product = _node(
        r'$Product',
        principalKeyFields: ['id'],
        fields: [_fld('id', 'String')],
      );
      expect(
        _render(_ir([product])),
        contains('ZorphySingleKeyDescriptor<Product>'),
      );
    });

    test('a composite identity narrows to the generated key record', () {
      final listing = _node(
        r'$Listing',
        principalKeyFields: ['sellerId', 'sku'],
        fields: [_fld('sellerId', 'String'), _fld('sku', 'String')],
      );
      final code = _render(_ir([listing]));
      expect(
        code,
        contains('ZorphyCompositeKeyDescriptor<Listing, ListingKey>'),
      );
    });

    test('a value takes the identity-free family interface', () {
      final greeting = _value(r'$Greeting');
      final code = _render(_ir([greeting]));
      expect(code, contains('implements ZorphyValueDescriptor<Greeting>'));
      expect(code, isNot(contains('ZorphyEntityDescriptor')));
    });
  });

  group('EntityDescriptorGenerator._pointerOf', () {
    test('an allocated pointer constant is read through its entity', () {
      final product = _node(
        r'$Product',
        principalKeyFields: ['id', 'sku'],
        fields: [_fld('id', 'String'), _fld('sku', 'String')],
      );
      final code = _render(
        _ir([product]),
        pointerConstNames: {
          r'$Product': const {'id': 'idPointer', 'sku': 'skuPointer'},
        },
      );
      expect(code, contains('path: Product.idPointer,'));
      expect(code, contains('path: Product.skuPointer,'));
      expect(code, isNot(contains("path: '/sku'")));
    });

    test('without an allocation the literal stays', () {
      final product = _node(
        r'$Product',
        principalKeyFields: ['id', 'sku'],
        fields: [_fld('id', 'String'), _fld('sku', 'String')],
      );
      final code = _render(_ir([product]));
      expect(code, contains("path: '/id'"));
      expect(code, contains("path: '/sku'"));
      expect(code, isNot(contains('Product.idPointer')));
    });
  });
}
