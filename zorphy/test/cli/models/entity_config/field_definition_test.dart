import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for `zorphy/lib/src/cli/models/entity_config/field_definition.dart`
/// (test pairing rule 9): [FieldDefinition] is a part of the entity_config
/// library, so its behavior is asserted through that library's public types.
void main() {
  group('FieldDefinition (entity_config part)', () {
    test('parses a nullable type with a json wire name', () {
      final f = FieldDefinition.parse('in_:String?:json=in');
      expect(f.name, 'in_');
      expect(f.type, 'String');
      expect(f.nullable, isTrue);
      expect(f.jsonName, 'in');
      expect(f.fullType, 'String?');
    });

    test('rejects an unknown extra meta token', () {
      expect(
        () => FieldDefinition.parse('a:String:json=x;extra'),
        throwsArgumentError,
      );
    });

    test('copyWith preserves the untouched wire name and flags', () {
      final f = FieldDefinition.parse('id:String:json=identifier;redacted');
      final copy = f.copyWith(type: 'int', nullable: true);
      expect(copy.name, 'id');
      expect(copy.type, 'int');
      expect(copy.nullable, isTrue);
      expect(copy.jsonName, 'identifier');
      expect(copy.redacted, isTrue);
    });
  });
}
