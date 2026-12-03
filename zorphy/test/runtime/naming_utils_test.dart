import 'package:test/test.dart';
import 'package:zorphy/src/cli/utils/naming_utils.dart';

void main() {
  group('NamingUtils.toPascalCase', () {
    test('capitalises each underscore/space/hyphen-delimited part', () {
      expect(NamingUtils.toPascalCase('user_name'), 'UserName');
      expect(NamingUtils.toPascalCase('user name'), 'UserName');
      expect(NamingUtils.toPascalCase('user-name'), 'UserName');
      expect(NamingUtils.toPascalCase('user__name'), 'UserName');
    });

    test('strips dollar signs before splitting', () {
      expect(NamingUtils.toPascalCase(r'$user$name'), 'Username');
    });

    test('uppercases the first char and preserves the rest', () {
      expect(NamingUtils.toPascalCase('userNAME'), 'UserNAME');
    });

    test('empty input yields empty', () {
      expect(NamingUtils.toPascalCase(''), '');
    });
  });

  group('NamingUtils.toSnakeCase', () {
    test('lowercases the leading char and underscores interior caps', () {
      expect(NamingUtils.toSnakeCase('UserName'), 'user_name');
      expect(NamingUtils.toSnakeCase('userName'), 'user_name');
    });

    test('single capital at index 0 is just lowercased', () {
      expect(NamingUtils.toSnakeCase('A'), 'a');
    });

    test('empty input yields empty', () {
      expect(NamingUtils.toSnakeCase(''), '');
    });
  });

  group('NamingUtils.toCamelCase', () {
    test('lowercases the first char of the Pascal form', () {
      expect(NamingUtils.toCamelCase('User_name'), 'userName');
    });

    test('empty input yields empty', () {
      expect(NamingUtils.toCamelCase(''), '');
    });
  });

  group('NamingUtils.singularize', () {
    test('ies -> y', () {
      expect(NamingUtils.singularize('categories'), 'category');
    });

    test('es -> strip es', () {
      expect(NamingUtils.singularize('boxes'), 'box');
    });

    test('s -> strip s', () {
      expect(NamingUtils.singularize('users'), 'user');
    });

    test('no trailing s is returned unchanged', () {
      expect(NamingUtils.singularize('user'), 'user');
    });
  });

  group('NamingUtils.isPrimitiveType', () {
    test('recognises every primitive', () {
      for (final t in const [
        'String',
        'int',
        'double',
        'bool',
        'num',
        'DateTime',
        'List',
        'Set',
        'Map',
        'dynamic',
        'Object',
        'Iterable',
        'Future',
        'Stream',
        'void',
        'Null',
      ]) {
        expect(NamingUtils.isPrimitiveType(t), isTrue, reason: t);
      }
    });

    test('rejects a non-primitive', () {
      expect(NamingUtils.isPrimitiveType('User'), isFalse);
    });
  });

  group('NamingUtils.isContainerType', () {
    test('List, Set, Map are containers', () {
      expect(NamingUtils.isContainerType('List'), isTrue);
      expect(NamingUtils.isContainerType('Set'), isTrue);
      expect(NamingUtils.isContainerType('Map'), isTrue);
    });

    test('other types are not containers', () {
      expect(NamingUtils.isContainerType('User'), isFalse);
    });
  });

  group('NamingUtils.extractTypeReferences', () {
    test('extracts capitalised identifiers including generics', () {
      expect(NamingUtils.extractTypeReferences('List<User>'), {'List', 'User'});
    });

    test('strips nullable markers', () {
      expect(NamingUtils.extractTypeReferences('User?'), {'User'});
    });

    test('ignores lower-case identifiers', () {
      expect(NamingUtils.extractTypeReferences('foo'), isEmpty);
    });

    test('includes underscores within a type name', () {
      expect(NamingUtils.extractTypeReferences('Foo_Bar'), {'Foo_Bar'});
    });
  });

  group('NamingUtils.smartSplit', () {
    test('splits top-level commas', () {
      expect(NamingUtils.smartSplit('a,b,c'), ['a', 'b', 'c']);
    });

    test('respects nested angle brackets', () {
      expect(NamingUtils.smartSplit('Map<String,int>,User'), [
        'Map<String,int>',
        'User',
      ]);
    });

    test('trims and drops empty parts', () {
      expect(NamingUtils.smartSplit(' a , , b ,'), ['a', 'b']);
    });

    test('empty input yields empty list', () {
      expect(NamingUtils.smartSplit(''), isEmpty);
    });
  });
}
