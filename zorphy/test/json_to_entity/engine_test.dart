// Paired tests for lib/src/json_to_entity/engine.dart (#1457).
library;

import 'package:test/test.dart';
import 'package:zorphy/src/json_to_entity/engine.dart';

void main() {
  group('dartFieldName', () {
    test('camelCases snake/kebab/space keys', () {
      expect(dartFieldName('first_name'), 'firstName');
      expect(dartFieldName('first-name'), 'firstName');
      expect(dartFieldName('last name'), 'lastName');
      expect(dartFieldName('user_id'), 'userId');
    });

    test('keyword-escapes with a trailing underscore', () {
      expect(dartFieldName('default'), 'default_');
      expect(dartFieldName('in'), 'in_');
      expect(dartFieldName('class'), 'class_');
    });

    test('leaves a clean identifier alone', () {
      expect(dartFieldName('name'), 'name');
      expect(dartFieldName('age'), 'age');
    });

    test('prefixes a leading digit', () {
      expect(dartFieldName('123'), '_123');
    });
  });

  group('wireNameFor', () {
    test('null when the Dart name equals the key', () {
      expect(wireNameFor('name', 'name'), isNull);
    });

    test('the original key when it differs', () {
      expect(wireNameFor('first-name', 'firstName'), 'first-name');
      expect(wireNameFor('default', 'default_'), 'default');
    });
  });

  group('parseJsonSchema', () {
    test('infers typed primitive lists', () {
      final schema = parseJsonSchema({
        'scores': [1, 2],
        'names': ['a'],
      }, 'R');
      final byName = {for (final f in schema.fields) f.dartName: f};
      expect(byName['scores']!.type, 'List<int>');
      expect(byName['names']!.type, 'List<String>');
    });

    test('an empty list is List<dynamic>', () {
      final schema = parseJsonSchema({'empty': <int>[]}, 'R');
      expect(schema.fields.single.type, 'List<dynamic>');
    });

    test('an ISO datetime is DateTime and an 8-digit string is String', () {
      final schema = parseJsonSchema({
        'iso': '2024-01-01T00:00:00.000Z',
        'compact': '20240101',
      }, 'R');
      final byName = {for (final f in schema.fields) f.dartName: f};
      expect(byName['iso']!.type, 'DateTime');
      expect(byName['compact']!.type, 'String');
    });

    test('null infers a nullable Object', () {
      final schema = parseJsonSchema({'note': null}, 'R');
      expect(schema.fields.single.type, 'Object');
      expect(schema.fields.single.nullable, isTrue);
    });

    test('a nested object is a dollar-prefixed cumulative entity', () {
      final schema = parseJsonSchema({
        'address': {'city': 'Izmir'},
      }, 'User');
      expect(schema.fields.single.type, r'$UserAddress');
      expect(schema.nested.single.name, 'UserAddress');
      expect(schema.nested.single.fields.map((f) => f.dartName), ['city']);
    });

    test('prefixNested false leaves the nested entity unprefixed', () {
      final schema = parseJsonSchema(
        {
          'address': {'city': 'Izmir'},
        },
        'User',
        prefixNested: false,
      );
      expect(schema.fields.single.type, r'$Address');
      expect(schema.nested.single.name, 'Address');
    });

    test('a list of objects is a List of the singularized nested entity', () {
      final schema = parseJsonSchema({
        'tags': [
          {'label': 'a'},
        ],
      }, 'Post');
      expect(schema.fields.single.type, r'List<$PostTag>');
      expect(schema.nested.single.name, 'PostTag');
    });

    test('renamed keys carry the original as the wire name', () {
      final schema = parseJsonSchema({
        'first-name': 'x',
        'default': 1,
        'user_id': 2,
      }, 'R');
      final byName = {for (final f in schema.fields) f.dartName: f};
      expect(byName['firstName']!.jsonName, 'first-name');
      expect(byName['default_']!.jsonName, 'default');
      expect(byName['userId']!.jsonName, 'user_id');
      expect(byName['firstName']!.type, 'String');
      expect(byName['default_']!.type, 'int');
    });

    test('a nullable marker strips the ? and marks nullable', () {
      final schema = parseJsonSchema({'age?': 3}, 'R');
      expect(schema.fields.single.dartName, 'age');
      expect(schema.fields.single.nullable, isTrue);
      expect(schema.fields.single.jsonName, isNull);
    });

    test('a non-object root throws a typed error', () {
      expect(
        () => parseJsonSchema([1, 2, 3], 'R'),
        throwsA(isA<NonObjectJsonException>()),
      );
      expect(
        () => parseJsonSchema('nope', 'R'),
        throwsA(isA<NonObjectJsonException>()),
      );
      expect(
        () => parseJsonSchema(null, 'R'),
        throwsA(isA<NonObjectJsonException>()),
      );
    });
  });
}
