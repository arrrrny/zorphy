// `@ZorphyMock` edge cases (pre-release hardening).
//
// `test/golden/mock_data_golden_test.dart` pins the happy path: a reserved
// preset seeds its field and an `example:` literal is copied verbatim. This
// file forces the corners the emitter's own contract names but no test covers:
// a preset name outside [ZorphyMockPresets.all], a hint whose shape does not
// fit the field's declared type, and an `example:` that beats a `preset:`.

import 'package:test/test.dart';
import 'package:zorphy/src/emitters/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

ZorphyFieldIr _field(String name, String type, {bool isNullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: isNullable);

ZorphyNodeIr _node(List<ZorphyFieldIr> fields) => ZorphyNodeIr(
  className: r'$Product',
  cleanName: 'Product',
  archetype: ArchetypeKind.entity,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'product',
  principalKeyFields: const ['id'],
  replaySafe: null,
  isSyntheticLeaf: false,
  fields: fields,
  typeParameters: const [],
);

/// The seed body of the `email` preset, as the emitter renders it.
final _emailLiteral = RegExp(r'[\w.]+@[\w.]+');

String _emit(List<ZorphyFieldIr> fields, Map<String, ZorphyMock> seeds) =>
    MockFixtureEmitter().emitForNode(_node(fields), mockSeeds: seeds);

void main() {
  group('@ZorphyMock — unknown preset', () {
    test('a consumer-defined preset falls through to the type default', () {
      final emitted = _emit(
        [_field('email', 'String')],
        {'email': const ZorphyMock(preset: 'consumer-defined')},
      );

      expect(emitted, isNot(matches(_emailLiteral)));
      expect(emitted, contains('email:'));
    });

    test('a near-miss preset name is not corrected to a reserved one', () {
      final emitted = _emit(
        [_field('email', 'String')],
        {'email': const ZorphyMock(preset: 'emails')},
      );

      expect(emitted, isNot(matches(_emailLiteral)));
    });
  });

  group('@ZorphyMock — hint does not fit the field type', () {
    test('a price preset on a bool field falls through', () {
      final emitted = _emit(
        [_field('inStock', 'bool')],
        {'inStock': const ZorphyMock(preset: ZorphyMockPresets.price)},
      );

      expect(emitted, contains('inStock:'));
      expect(
        emitted,
        isNot(matches(RegExp(r'inStock:\s*-?\d'))),
        reason:
            'a mismatched preset must leave the type-derived bool default in '
            'place, never a numeric price literal',
      );
    });

    test('an example of the wrong shape falls through', () {
      final emitted = _emit(
        [_field('label', 'String')],
        {'label': const ZorphyMock(example: 42)},
      );

      expect(emitted, isNot(contains('42')));
      expect(emitted, contains('label:'));
    });

    test('a preset on a nullable field still seeds', () {
      final emitted = _emit(
        [_field('email', 'String', isNullable: true)],
        {'email': const ZorphyMock(preset: ZorphyMockPresets.email)},
      );

      expect(emitted, matches(_emailLiteral));
    });
  });

  group('@ZorphyMock — precedence and stray hints', () {
    test('example wins over preset when both fit the field', () {
      final emitted = _emit(
        [_field('email', 'String')],
        {
          'email': const ZorphyMock(
            preset: ZorphyMockPresets.email,
            example: 'seed@example.org',
          ),
        },
      );

      expect(emitted, contains('seed@example.org'));
      expect(emitted, isNot(contains('user@example.com')));
    });

    test('a hint for a field the node does not declare is ignored', () {
      final emitted = _emit(
        [_field('label', 'String')],
        {'ghost': const ZorphyMock(preset: ZorphyMockPresets.uuid)},
      );

      expect(emitted, contains('class ProductMockData'));
      expect(emitted, isNot(contains('ghost')));
    });
  });
}
