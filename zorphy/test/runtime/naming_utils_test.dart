// Mutation-coverage suite for CLI naming utilities (specs/440 row 61):
// pure string helpers — exhaustive branch pinning of case conversion,
// singularization, type classification, type-reference extraction and the
// bracket-aware splitter.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/utils/naming_utils.dart';

void main() {
  group('toPascalCase', () {
    test('underscore split', () {
      expect(NamingUtils.toPascalCase('order_item'), 'OrderItem');
    });

    test('dash and space splits', () {
      expect(NamingUtils.toPascalCase('order-item two'), 'OrderItemTwo');
    });

    test('dollar signs are stripped everywhere', () {
      expect(NamingUtils.toPascalCase(r'$Order'), 'Order');
      // Stripping happens before splitting: no separator remains, so the
      // halves fuse into one word.
      expect(NamingUtils.toPascalCase(r'user$name'), 'Username');
    });

    test('empty parts from repeated or edge separators', () {
      expect(NamingUtils.toPascalCase('_x__y'), 'XY');
      expect(NamingUtils.toPascalCase('-foo'), 'Foo');
      expect(NamingUtils.toPascalCase('foo_'), 'Foo');
      expect(NamingUtils.toPascalCase(''), '');
      expect(NamingUtils.toPascalCase('__'), '');
    });

    test('single-char and already-pascal inputs', () {
      expect(NamingUtils.toPascalCase('a'), 'A');
      expect(NamingUtils.toPascalCase('FooBar'), 'FooBar');
    });
  });

  group('toSnakeCase', () {
    test('pascal to snake with leading char untouched', () {
      expect(NamingUtils.toSnakeCase('OrderItem'), 'order_item');
      expect(NamingUtils.toSnakeCase('Foo'), 'foo');
    });

    test('runs of capitals each get an underscore', () {
      expect(NamingUtils.toSnakeCase('XMLParser'), 'x_m_l_parser');
    });

    test('already snake round-trips', () {
      expect(NamingUtils.toSnakeCase('order_item'), 'order_item');
      expect(NamingUtils.toSnakeCase('order'), 'order');
    });
  });

  group('toCamelCase', () {
    test('lowercases only the first char', () {
      expect(NamingUtils.toCamelCase('OrderItem'), 'orderItem');
      expect(NamingUtils.toCamelCase('a'), 'a');
    });

    test('empty stays empty', () {
      expect(NamingUtils.toCamelCase(''), '');
      expect(NamingUtils.toCamelCase('_x'), 'x');
    });
  });

  group('singularize', () {
    test('ies becomes y', () {
      expect(NamingUtils.singularize('categories'), 'category');
      expect(NamingUtils.singularize('cities'), 'city');
    });

    test('es is trimmed before bare s', () {
      expect(NamingUtils.singularize('boxes'), 'box');
      expect(NamingUtils.singularize('addresses'), 'address');
    });

    test('bare s trimmed', () {
      expect(NamingUtils.singularize('orders'), 'order');
      expect(NamingUtils.singularize('s'), '');
    });

    test('no match returns unchanged', () {
      expect(NamingUtils.singularize('data'), 'data');
      expect(NamingUtils.singularize(''), '');
    });
  });

  group('isPrimitiveType', () {
    test('every primitive member is recognized', () {
      for (final t in [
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

    test('non-members are rejected', () {
      expect(NamingUtils.isPrimitiveType('Order'), isFalse);
      expect(NamingUtils.isPrimitiveType(''), isFalse);
      expect(NamingUtils.isPrimitiveType('string'), isFalse);
      expect(NamingUtils.isPrimitiveType('Int'), isFalse);
    });
  });

  group('isContainerType', () {
    test('the three containers', () {
      expect(NamingUtils.isContainerType('List'), isTrue);
      expect(NamingUtils.isContainerType('Set'), isTrue);
      expect(NamingUtils.isContainerType('Map'), isTrue);
    });

    test('near misses', () {
      expect(NamingUtils.isContainerType('Iterable'), isFalse);
      expect(NamingUtils.isContainerType('String'), isFalse);
      expect(NamingUtils.isContainerType(''), isFalse);
    });
  });

  group('extractTypeReferences', () {
    test('nested generics collect every capitalized root', () {
      expect(NamingUtils.extractTypeReferences('Map<String, List<User?>>'), {
        'Map',
        'String',
        'List',
        'User',
      });
    });

    test('leading dollars are captured with the name', () {
      expect(NamingUtils.extractTypeReferences(r'$Order'), {r'$Order'});
      expect(NamingUtils.extractTypeReferences(r'$$Foo'), {r'$$Foo'});
    });

    test('digits inside names are kept', () {
      expect(NamingUtils.extractTypeReferences('Utf8'), {'Utf8'});
    });

    test('lowercase-only names yield nothing', () {
      expect(NamingUtils.extractTypeReferences('foo'), isEmpty);
      expect(NamingUtils.extractTypeReferences(''), isEmpty);
    });
  });

  group('smartSplit', () {
    test('plain commas', () {
      expect(NamingUtils.smartSplit('a,b'), ['a', 'b']);
      expect(NamingUtils.smartSplit('a'), ['a']);
    });

    test('commas inside brackets stay', () {
      expect(NamingUtils.smartSplit('Map<String,int>,x'), [
        'Map<String,int>',
        'x',
      ]);
      expect(NamingUtils.smartSplit('List<Map<String,int>>,y'), [
        'List<Map<String,int>>',
        'y',
      ]);
    });

    test('parts are trimmed', () {
      expect(NamingUtils.smartSplit(' a , b '), ['a', 'b']);
    });

    test('empty parts are skipped', () {
      expect(NamingUtils.smartSplit('a,,b'), ['a', 'b']);
      expect(NamingUtils.smartSplit('a,  ,b'), ['a', 'b']);
      expect(NamingUtils.smartSplit('a,'), ['a']);
      expect(NamingUtils.smartSplit(',a'), ['a']);
      expect(NamingUtils.smartSplit(''), <String>[]);
      expect(NamingUtils.smartSplit(','), <String>[]);
      expect(NamingUtils.smartSplit(' , '), <String>[]);
    });
  });
}
