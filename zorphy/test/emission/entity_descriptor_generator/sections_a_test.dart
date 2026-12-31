// Paired test for
// zorphy/lib/src/emission/entity_descriptor_generator/sections_a.dart: the
// core descriptor sections (constructor, typeName, the identity members) and
// the compose arm, each gated on the identity flag.
//
// Review finding on arrrrny/zorphy#1168: a changed generator part must carry
// its mirrored asserting test (AGENTS.md §3.9), and the combined descriptor
// test is not a substitute for the pair.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_descriptor_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyUserMemberIr _getter(String name) => ZorphyUserMemberIr(
  name: name,
  isFactory: false,
  returnType: 'String?',
  typeParameters: const [],
  parameters: const [],
  bodySource: 'null',
  bodyIsLambda: true,
);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyUserMemberIr> computedGetters = const [],
  List<String> principalKeyFields = const ['id'],
  String? migrateWireName,
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: principalKeyFields,
  fields: fields,
  computedGetters: computedGetters,
  migrateWireName: migrateWireName,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

String _render(
  PolymorphicIr ir, {
  Map<String, Object?> Function(Map<String, Object?>, int)? migrateWire,
}) => ZorphyEmitter().emitSpecs(
  EntityDescriptorGenerator(ir, migrateWire: migrateWire).descriptorClasses(),
);

void main() {
  group('EntityDescriptorGenerator._descriptorSectionsA', () {
    test('typeName is the clean name on both families', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final input = _node(
        r'$UpdateAddressInput',
        archetype: ArchetypeKind.value,
        fields: [_fld('street', 'String')],
        principalKeyFields: const [],
      );
      final code = _render(_ir([product, input]));
      expect(code, contains("return 'Product';"));
      expect(code, contains("return 'UpdateAddressInput';"));
    });

    test('a value descriptor stops at the shared surface', () {
      final input = _node(
        r'$UpdateAddressInput',
        archetype: ArchetypeKind.value,
        fields: [_fld('street', 'String')],
        principalKeyFields: const [],
      );
      final code = _render(_ir([input]));
      for (final member in const [
        'schemaVersion',
        'migrateWire',
        'principalKeyFields',
        'principalKeyField',
        'encodeKey',
        'validateKey',
        'keyDigest',
        'keyComponent',
        'conflictingPaths',
        'composePatches',
      ]) {
        expect(code, isNot(contains(member)), reason: '$member is identity');
      }
      // fieldByPath is part of the shared surface.
      expect(code, contains('fieldByPath'));
    });

    test('an entity descriptor carries the identity sections', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      for (final member in const [
        'schemaVersion',
        'migrateWire',
        'principalKeyFields',
        'principalKeyField',
        'encodeKey',
        'validateKey',
        'keyDigest',
        'keyComponent',
        'conflictingPaths',
        'composePatches',
        'fieldByPath',
      ]) {
        expect(code, contains(member), reason: '$member is an entity section');
      }
    });

    test('principalKeyField is emitted for a scalar identity only', () {
      final single = _node(
        r'$Product',
        principalKeyFields: ['id'],
        fields: [_fld('id', 'String')],
      );
      final composite = _node(
        r'$Listing',
        principalKeyFields: ['sellerId', 'sku'],
        fields: [_fld('sellerId', 'String'), _fld('sku', 'String')],
      );
      final singleCode = _render(_ir([single]));
      expect(singleCode, contains('get principalKeyField {'));
      expect(
        singleCode,
        contains('return principalKeyFields.single;'),
        reason:
            'the single-key getter body is the typed .single return '
            '(#1692 conversion)',
      );
      expect(
        _render(_ir([composite])),
        isNot(contains('get principalKeyField {')),
      );
    });

    test('the node\'s own upcaster name wins over the generator fallback', () {
      final named = _node(
        r'$Product',
        fields: [_fld('id', 'String')],
        migrateWireName: 'migrateProduct',
      );
      expect(_render(_ir([named])), contains('return migrateProduct;'));

      final plain = _node(r'$Order', fields: [_fld('id', 'String')]);
      // Deprecated tear-off with no resolvable name: the emitter must NOT emit
      // an unbound bare `migrateWire` identifier — the getter yields null.
      final plainCode = _render(
        _ir([plain]),
        migrateWire: (raw, fromVersion) => raw,
      );
      expect(plainCode, isNot(contains('return migrateWire;')));
      expect(plainCode, contains('return null;'));
    });

    test('emits the key digest, field lookup and conflict path bodies', () {
      final listing = _node(
        r'$Listing',
        principalKeyFields: ['sellerId', 'sku'],
        fields: [_fld('sellerId', 'String'), _fld('sku', 'String')],
      );
      final code = _render(_ir([listing]));
      expect(
        code,
        contains("return _keySegment('sellerId', entity.sellerId) +"),
      );
      expect(code, contains("_keySegment('sku', entity.sku);"));
      expect(
        code,
        contains(
          'ZorphyDescriptorField<Listing, Object?>? fieldByPath(String jsonPointer)',
        ),
      );
      expect(code, contains('return _descriptorByPointer(jsonPointer);'));
      expect(code, contains('return a.conflictingPaths(b);'));
    });

    test('a computed principal key is not writable', () {
      // There is no copyWith parameter for a computed getter, so its write
      // bridge degrades to the entity itself (issue #972).
      final node = _node(
        r'$Product',
        fields: [_fld('id', 'String')],
        computedGetters: [_getter('computedId')],
        principalKeyFields: ['computedId'],
      );
      final code = _render(_ir([node]));
      expect(code, contains("'computedId'"));
      expect(code, isNot(contains('copyWith(computedId')));
    });
  });

  group('EntityDescriptorGenerator._descriptorSectionsC', () {
    test('fieldByPath routes through the tokenized resolver (issue #1450)', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      // Fixed: the generated fieldByPath delegates to the combined-list
      // resolver (flat + nested leaves, RFC 6901 tokenized, wire-aware)
      // instead of the single naive `field.name == name` compare.
      expect(code, contains('_descriptorByPointer(jsonPointer)'));
      expect(code, contains('_descriptorAllFields'));
      expect(code, isNot(contains('field.name == name')));
    });

    test('conflictingPaths delegates to ZorphyPatchAlgebra (issue #1450)', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      // Fixed: the descriptor delegates to the algebra (token-boundary
      // changed-path intersection) instead of intersecting toWire() keys.
      expect(code, contains('a.conflictingPaths(b)'));
      expect(code, isNot(contains('toWire().keys')));
      expect(code, isNot(contains('intersection(theirs)')));
    });
  });

  group('EntityDescriptorGenerator.keyDigestOf (issue #1274)', () {
    test(
      'a single-key descriptor digests the typed key through _keySegment',
      () {
        final product = _node(r'$Product', fields: [_fld('id', 'String')]);
        final code = _render(_ir([product]));

        expect(code, contains('String keyDigestOf(Object key)'));
        // The parameter is `Object`, so the declared key type is checked at
        // runtime: a wrongly typed key is an ArgumentError, never a digest
        // that happens to match the String key of the same text.
        expect(code, contains('if (key is! String) {'));
        expect(
          code,
          contains("throw ArgumentError.value(key, 'id', 'expected String');"),
        );
        expect(code, contains("return _keySegment('id', key);"));
      },
    );

    test('a nullable single key checks the declared nullable type', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String?')]);
      final code = _render(_ir([product]));

      expect(code, contains('if (key is! String?) {'));
      expect(
        code,
        contains("throw ArgumentError.value(key, 'id', 'expected String?');"),
      );
    });

    test(
      'a composite-key descriptor walks its components in declaration order',
      () {
        final listing = _node(
          r'$Listing',
          principalKeyFields: ['sellerId', 'sku'],
          fields: [_fld('sellerId', 'String'), _fld('sku', 'String?')],
        );
        final code = _render(_ir([listing]));

        expect(code, contains('String keyDigestOf(ListingKey key)'));
        expect(
          code,
          contains(
            "return _keySegment('sellerId', key.sellerId) + "
            "_keySegment('sku', key.sku);",
          ),
        );
      },
    );

    test('a value descriptor carries no key digest member', () {
      final input = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        fields: [_fld('street', 'String')],
        principalKeyFields: const [],
      );
      final code = _render(_ir([input]));

      expect(code, isNot(contains('keyDigestOf')));
    });
  });

  group('issue #1450 descriptor emission fixes', () {
    test('migrateWire getter returns the bound qualified name', () {
      final product = _node(
        r'$Product',
        fields: [_fld('id', 'String')],
        migrateWireName: 'upcastProduct',
      );
      final code = _render(_ir([product]));
      // Fix 3: a bound reference to the parsed upcaster, never an unbound
      // bare `migrateWire` identifier.
      expect(code, contains('return upcastProduct;'));
      expect(code, isNot(contains('return migrateWire;')));
    });
  });

    test('a \$-bearing principal key is escaped in the descriptor key segments (#534)', () {
      final product = _node(
        r'$Packed$',
        fields: [_fld(r'id$', 'String'), _fld('name', 'String')],
        principalKeyFields: const [r'id$'],
      );
      final code = _render(_ir([product]));
      expect(code, contains(r'\$'));
      expect(code, isNot(contains(r"'\$id\$'")));
    });

}
