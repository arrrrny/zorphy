// Mutation kill set for `lib/src/emission/emission_name_helpers.dart` (specs/440 row 31).
//
// Exercises every helper with the edge inputs each guards: empty vs non-empty
// PascalCase, the synthesized `$` prefix, and single-quote/backslash escaping.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';

void main() {
  group('concreteTypeName', () {
    test('strips the synthesized dollar prefix', () {
      expect(concreteTypeName(r'$User'), 'User');
      expect(concreteTypeName(r'$$all'), 'all');
    });
    test('leaves a name without a dollar unchanged', () {
      expect(concreteTypeName('User'), 'User');
    });
  });

  group('pascalCase', () {
    test('upper-cases the first character', () {
      expect(pascalCase('user'), 'User');
      expect(pascalCase('already'), 'Already');
    });
    test('an empty name is returned unchanged', () {
      expect(pascalCase(''), '');
    });
  });

  group('dartStringLiteral / dartStringContents', () {
    test('wraps a plain value in single quotes', () {
      expect(dartStringLiteral('price'), "'price'");
    });
    test('escapes a dollar sign so it is not an interpolation', () {
      expect(dartStringLiteral(r'$price'), r"'\$price'");
      expect(dartStringContents(r'$$all'), r'\$\$all');
    });
    test('escapes a single quote and a backslash', () {
      expect(dartStringContents("a'b"), r"a\'b");
      expect(dartStringContents('a\\b'), r'a\\b');
    });
  });
}