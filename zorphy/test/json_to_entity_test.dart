import 'package:test/test.dart';
import 'package:zorphy/json_to_entity.dart';

void main() {
  group('JsonToEntity.parse', () {
    test('primitive fields keep their inferred type', () {
      final result = JsonToEntity().parse({
        'name': 'Ada',
        'age': 36,
        'score': 1.5,
        'active': true,
      }, 'Person');

      expect(result.name, 'Person');
      expect(result.nested, isEmpty);
      expect(result.fields.map((f) => f.name), [
        'name',
        'age',
        'score',
        'active',
      ]);
      expect(result.fields.map((f) => f.type), [
        'String',
        'int',
        'double',
        'bool',
      ]);
      expect(result.fields.map((f) => f.nullable), everyElement(isFalse));
    });

    test('a DateTime-parseable string is inferred as DateTime', () {
      final result = JsonToEntity().parse({
        'created': '2026-12-13T10:00:00Z',
      }, 'Stamp');

      expect(result.fields.single.type, 'DateTime');
    });

    test('a null value makes the field nullable Object, not dynamic', () {
      final result = JsonToEntity().parse({'meta': null}, 'Node');

      expect(result.fields.single.type, 'Object');
      expect(result.fields.single.nullable, isTrue);
      expect(result.fields.single.fullType, 'Object?');
    });

    test('an 8-digit numeric string is a String, not a DateTime', () {
      final result = JsonToEntity().parse({'stamp': '20240101'}, 'S');

      expect(result.fields.single.type, 'String');
    });

    test('a trailing ? marks the field nullable and strips from the name', () {
      final result = JsonToEntity().parse({'title?': 'x'}, 'Doc');

      expect(result.fields.single.name, 'title');
      expect(result.fields.single.nullable, isTrue);
    });

    test(
      'a nested object becomes a nested entity and a dollar-prefixed field',
      () {
        final result = JsonToEntity().parse({
          'address': {'street': 'Main', 'zip': 12345},
        }, 'User');

        expect(result.nested, hasLength(1));
        final address = result.nested.single;
        expect(address.name, 'UserAddress');
        expect(address.fields.map((f) => f.name), ['street', 'zip']);
        expect(result.fields.single.name, 'address');
        expect(result.fields.single.type, r'$UserAddress');
      },
    );

    test('prefixNested: false leaves the nested entity unprefixed', () {
      final result = JsonToEntity(prefixNested: false).parse({
        'address': {'street': 'Main'},
      }, 'User');

      expect(result.nested.single.name, 'Address');
      expect(result.fields.single.type, r'$Address');
    });

    test('a list of objects becomes a List of the nested entity', () {
      final result = JsonToEntity().parse({
        'tags': [
          {'label': 'a'},
        ],
      }, 'Post');

      final tags = result.nested.single;
      expect(tags.name, 'PostTag');
      expect(result.fields.single.type, r'List<$PostTag>');
    });

    test('a list of primitives infers the element type', () {
      final result = JsonToEntity().parse({
        'scores': [1, 2],
      }, 'Run');

      expect(result.fields.single.type, 'List<int>');
      expect(result.nested, isEmpty);
    });

    group('singularize', () {
      test('ies becomes y', () {
        final result = JsonToEntity().parse({
          'companies': [
            {'id': 1},
          ],
        }, 'Org');
        expect(result.nested.single.name, 'OrgCompany');
      });

      test('es is removed', () {
        final result = JsonToEntity().parse({
          'boxes': [
            {'id': 1},
          ],
        }, 'Org');
        expect(result.nested.single.name, 'OrgBox');
      });

      test('a trailing s is removed', () {
        final result = JsonToEntity().parse({
          'items': [
            {'id': 1},
          ],
        }, 'Org');
        expect(result.nested.single.name, 'OrgItem');
      });

      test('a word without a plural suffix is unchanged', () {
        final result = JsonToEntity().parse({
          'data': [
            {'id': 1},
          ],
        }, 'Org');
        expect(result.nested.single.name, 'OrgData');
      });
    });

    group('toPascal', () {
      test('splits on underscores, spaces and dashes', () {
        final result = JsonToEntity().parse({
          'first_name': {'x': 1},
          'last name': {'x': 1},
          'phone-number': {'x': 1},
        }, 'P');
        expect(result.nested.map((n) => n.name), [
          'PFirstName',
          'PLastName',
          'PPhoneNumber',
        ]);
      });

      test('an empty segment contributes nothing', () {
        final result = JsonToEntity().parse({
          'a__b': {'x': 1},
        }, 'P');
        expect(result.nested.single.name, 'PAB');
      });
    });
  });

  group('Field.fullType', () {
    test('a nullable field gets a trailing ?', () {
      expect(Field('a', 'String', true).fullType, 'String?');
    });

    test('an already-nullable type is not doubled', () {
      expect(Field('a', 'String?', true).fullType, 'String?');
    });

    test('a non-nullable field is unchanged', () {
      expect(Field('a', 'int', false).fullType, 'int');
    });
  });
}
