import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

void main() {
  group('EntityConfig.typeParams (issue #1503)', () {
    test('defaults to an empty list, keeping the config non-generic', () {
      const config = EntityConfig(name: 'Todo');
      expect(config.typeParams, isEmpty);
    });

    test('copyWith carries a type-parameter list and preserves the rest', () {
      final config = const EntityConfig(name: 'Todo').copyWith(
        typeParams: const ['T', 'U'],
      );
      expect(config.typeParams, ['T', 'U']);
      expect(config.name, 'Todo');
    });

    test('an explicit empty list equals the default (no generic surface)', () {
      const withEmpty = EntityConfig(name: 'Todo', typeParams: []);
      const plain = EntityConfig(name: 'Todo');
      expect(withEmpty.typeParams, plain.typeParams);
      expect(withEmpty.typeParams, isEmpty);
    });
  });
}