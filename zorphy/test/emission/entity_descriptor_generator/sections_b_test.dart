// Paired test for
// zorphy/lib/src/emission/entity_descriptor_generator/sections_b.dart: the wire
// sections every family carries, and the key/index/diff sections that only an
// identity-bearing descriptor emits.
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

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  List<ZorphyFieldIr> fields = const [],
  List<String> principalKeyFields = const ['id'],
  List<ZorphyIndexIr> indexes = const [],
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
  indexes: indexes,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

String _render(PolymorphicIr ir) => ZorphyEmitter().emitSpecs(
  EntityDescriptorGenerator(ir).descriptorClasses(),
);

void main() {
  group('EntityDescriptorGenerator._descriptorSectionsB', () {
    test('decodeKey is emitted for an identity only', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final input = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        fields: [_fld('street', 'String')],
        principalKeyFields: const [],
      );
      expect(_render(_ir([product])), contains('decodeKey'));
      expect(_render(_ir([input])), isNot(contains('decodeKey')));
    });

    test('fields is on both families and lists the visible payload', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final input = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        fields: [_fld('street', 'String')],
        principalKeyFields: const [],
      );
      final entityCode = _render(_ir([product]));
      final valueCode = _render(_ir([input]));
      expect(entityCode, contains('get fields'));
      expect(entityCode, contains("'id'"));
      expect(valueCode, contains('get fields'));
      expect(valueCode, contains("'street'"));
    });

    test('indexes is entity-only and reads the generated constants', () {
      final plain = _node(r'$Product', fields: [_fld('id', 'String')]);
      expect(
        _render(_ir([plain])),
        contains('return const <ZorphyIndex<Product>>[];'),
      );

      final indexed = _node(
        r'$Order',
        fields: [_fld('id', 'String')],
        indexes: [
          ZorphyIndexIr(fields: const ['id']),
        ],
      );
      expect(_render(_ir([indexed])), contains('return OrderIndexes.all;'));

      final input = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
      );
      expect(_render(_ir([input])), isNot(contains('indexes')));
    });

    test('diff and applyPatch are entity-only', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final input = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
      );
      final entityCode = _render(_ir([product]));
      expect(entityCode, contains('applyPatch'));
      expect(entityCode, contains('return patch.apply(entity);'));
      expect(entityCode, contains('diff('));

      final valueCode = _render(_ir([input]));
      expect(valueCode, isNot(contains('applyPatch')));
      expect(valueCode, isNot(contains('diff(')));
    });

    test('toWire and fromWire are on both families and forward the mode', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final input = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
      );
      final code = _render(_ir([product, input]));
      expect(code, contains('return entity.toWire();'));
      expect(code, contains('return Product.fromWire(raw, mode: mode);'));
      expect(code, contains('return Input.fromWire(raw, mode: mode);'));
      expect(code, contains('ZorphyWireMode.tolerant'));
    });

    test('an identity entity with a composite key emits no principalKeyOf (L229)', () {
    // identity && singleKey must be false for a multi-key identity: the `||`
    // mutant would wrongly emit principalKeyOf.
    final composite = _node(
      r'$Item',
      fields: [_fld('id', 'String'), _fld('name', 'String')],
      principalKeyFields: const ['id', 'name'],
    );
    expect(_render(_ir([composite])), isNot(contains('principalKeyOf')));
  });

  test('a non-identity entity with a composite key emits no principalKeyOf (L229 &&->||)', () {
    // identity=false && !singleKey=false must be false; the &&->|| mutant
    // (identity || !singleKey) would wrongly emit principalKeyOf here.
    final valueComposite = _node(
      r'$Input',
      archetype: ArchetypeKind.value,
      fields: [_fld('id', 'String'), _fld('name', 'String')],
      principalKeyFields: const ['id', 'name'],
    );
    expect(_render(_ir([valueComposite])), isNot(contains('principalKeyOf')));
  });

  test('principalKeyOf is emitted for a scalar identity only', () {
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
      final input = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        principalKeyFields: const [],
      );
      expect(_render(_ir([single])), contains('return entity.id;'));
      expect(_render(_ir([composite])), isNot(contains('principalKeyOf')));
      expect(_render(_ir([input])), isNot(contains('principalKeyOf')));
    });
  });

  group(
    'EntityDescriptorGenerator.patchFromWire + keyDigestFromMap (#1274)',
    () {
      // The emitter formats long expressions across lines; the assertions on
      // expression SHAPE therefore read a whitespace-collapsed view (single
      // spaces, no newlines), while identifier-level `contains` stays verbatim.
      String flat(String code) => code.replaceAll(RegExp(r'\s+'), ' ');

      test('patchFromWire delegates to the entity patch static and folds to ZorphyPatch<T>', () {
        final product = _node(r'$Product', fields: [_fld('id', 'String')]);
        final code = flat(_render(_ir([product])));

        expect(
          code,
          contains('ZorphyBoundaryResult<ZorphyPatch<Product>> patchFromWire('),
        );
        // No wire mode: the concrete patch decoder owns the envelope policy.
        expect(code, contains('patchFromWire( Map<String, Object?> raw, )'));
        expect(
          code,
          contains(
            'return ProductPatch.fromWire(raw) '
            '.fold<ZorphyBoundaryResult<ZorphyPatch<Product>>>(',
          ),
        );
        expect(
          code,
          contains('(value) => BoundaryOk<ZorphyPatch<Product>>(value)'),
        );
        expect(code, contains('targetType: error.targetType'));
        expect(code, contains('violations: error.violations'));
      });

      test('keyDigestFromMap validates through decodeKey and formats through _keySegment', () {
        final listing = _node(
          r'$Listing',
          principalKeyFields: ['sellerId', 'sku'],
          fields: [_fld('sellerId', 'String'), _fld('sku', 'String?')],
        );
        final code = flat(_render(_ir([listing])));

        expect(
          code,
          contains('ZorphyBoundaryResult<String> keyDigestFromMap('),
        );
        expect(code, contains('final decoded = decodeKey(key);'));
        // The digest formats the DECODED key, never the raw map: a future
        // normalizing decodeKey cannot break parity with keyDigest(entity).
        expect(
          code,
          contains('return decoded.fold<ZorphyBoundaryResult<String>>('),
        );
        expect(code, contains('(value) => BoundaryOk<String>('));
        expect(
          code,
          contains(
            "_keySegment('sellerId', value.sellerId) + "
            "_keySegment('sku', value.sku)",
          ),
        );
        expect(code, contains('(error) => BoundaryErr<String>('));
        expect(code, contains('targetType: error.targetType,'));
        expect(code, contains('violations: error.violations,'));
      });

      test('neither wire member is emitted for a value descriptor', () {
        final input = _node(
          r'$Input',
          archetype: ArchetypeKind.value,
          fields: [_fld('street', 'String')],
          principalKeyFields: const [],
        );
        final code = _render(_ir([input]));

        expect(code, isNot(contains('patchFromWire')));
        expect(code, isNot(contains('keyDigestFromMap')));
      });
    },
  );
}
