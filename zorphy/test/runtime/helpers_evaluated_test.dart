// Evaluated behavioral tests for the pure helpers in lib/src/helpers.dart
// (issue #419 — raise the runtime mutation sweep on helpers.dart to 100% by
// asserting the helpers' real behavior, not shape). Spawn-free: this file is
// part of the fast mutation scope (test/runtime/).

import 'package:test/test.dart';
import 'package:zorphy/src/helpers.dart';

void main() {
  group('helpers.replaceDollarTypesWithConcrete (evaluated, #419)', () {
    test(r'strips $ from a plain interface type', () {
      expect(replaceDollarTypesWithConcrete(r'$DraftA'), 'DraftA');
    });

    test(r'strips $ recursively inside generics', () {
      expect(
        replaceDollarTypesWithConcrete(r'Map<String, $Child>'),
        'Map<String, Child>',
      );
      expect(
        replaceDollarTypesWithConcrete(r'List<List<$Item>>'),
        'List<List<Item>>',
      );
    });

    test('preserves outer nullability (mutant: drops ? -> killed)', () {
      expect(replaceDollarTypesWithConcrete(r'$DraftA?'), 'DraftA?');
      expect(replaceDollarTypesWithConcrete('String?'), 'String?');
    });

    test('leaves concrete types untouched', () {
      expect(replaceDollarTypesWithConcrete('String'), 'String');
      expect(replaceDollarTypesWithConcrete('int'), 'int');
    });

    test(r'strips $ only after the last dot of a prefixed base', () {
      // Prefix kept, $ removed from the type segment only.
      expect(replaceDollarTypesWithConcrete(r'foo.$Bar'), 'foo.Bar');
      expect(
        replaceDollarTypesWithConcrete(r'foo.$Outer<$Inner>'),
        'foo.Outer<Inner>',
      );
    });

    test('splits multiple generic args at top level only', () {
      expect(
        replaceDollarTypesWithConcrete(r'Map<$K, List<$V>>'),
        'Map<K, List<V>>',
      );
      // Nested comma inside inner brackets must not split the outer arg.
      expect(
        replaceDollarTypesWithConcrete(r'Map<String, Map<$A, $B>>'),
        'Map<String, Map<A, B>>',
      );
    });

    test('inner nullable generic arg keeps its ?', () {
      expect(replaceDollarTypesWithConcrete(r'List<$Item?>'), 'List<Item?>');
    });

    test('closing bracket before the opening one is not a generic', () {
      // Kills both negations of `lastBracket > firstBracket`: with `>` before
      // any `<`, indexOf('<') == -1 so the generic path is skipped entirely.
      // A `>` with a `<` AFTER it (lastIndexOf('>') < indexOf('<')) is not a
      // generic either — e.g. 'a>b<c' keeps the simple path.
      expect(replaceDollarTypesWithConcrete('a>b<c'), 'a>b<c');
    });

    test('generic brackets must nest to be treated as one generic', () {
      // Kills the `char == '<'` / `char == '>'` -> `!=` mutants: with those
      // flipped, the bracket-depth tracking inverts and the output changes.
      expect(
        replaceDollarTypesWithConcrete('Map<String, List<int>>'),
        'Map<String, List<int>>',
      );
      expect(
        replaceDollarTypesWithConcrete(r'Map<List<$A, $B>, $C>'),
        'Map<List<A, B>, C>',
      );
      expect(
        replaceDollarTypesWithConcrete(r'Map<String, Map<$A,$B>>'),
        'Map<String, Map<A,B>>',
      );
    });

    test(r'top-level comma split with $ args on both sides', () {
      // Kills the `bracketDepth == 0` -> `!= 0` mutant on the comma branch:
      // at top level (depth 0) the comma MUST split the arguments.
      expect(replaceDollarTypesWithConcrete(r'Map<$K, $V>'), 'Map<K, V>');
      expect(replaceDollarTypesWithConcrete('Map<int, int>'), 'Map<int, int>');
    });

    test('a comma inside nested brackets must NOT split the outer args', () {
      // Kills the `char == ',' && bracketDepth == 0` -> `||` mutant: under
      // `||` a nested comma (depth > 0) would wrongly split.
      expect(
        replaceDollarTypesWithConcrete('Map<String, Map<int, int>>'),
        'Map<String, Map<int, int>>',
      );
    });

    test('generic base and inner content use exact bracket offsets', () {
      // Kills the substring offset-swap mutants (54/55): the base is
      // everything before the FIRST '<' and the inner content is between
      // firstBracket+1 and lastBracket.
      expect(replaceDollarTypesWithConcrete(r'List<$A>'), 'List<A>');
      expect(
        replaceDollarTypesWithConcrete(r'Map<$K, List<$V>>'),
        'Map<K, List<V>>',
      );
    });

    test(
      'prefixed generic keeps the whole prefix and cleans only the tail',
      () {
        // Kills the lastIndexOf('.') ± 1 mutants on the generic path.
        expect(replaceDollarTypesWithConcrete(r'p.q.r<$X>'), 'p.q.r<X>');
      },
    );

    test('simple prefixed type cleans only after the LAST dot', () {
      // Kills the lastIndexOf('.') ± 1 mutants on the simple path: only the
      // segment after the last dot has its $ stripped.
      expect(replaceDollarTypesWithConcrete(r'foo.$Bar.Baz'), r'foo.$Bar.Baz');
    });

    test('inner nullable generic arg keeps its ?', () {
      // Kills the `input.length - 1` -> `+ 1` mutant on the simple path.
      expect(replaceDollarTypesWithConcrete(r'List<$X?>'), 'List<X?>');
    });

    test('bracket depth inc/dec keep nested generics intact', () {
      // Kills the `bracketDepth++` / `bracketDepth--` mutants: with the
      // depth tracking broken, nested brackets mis-split the arguments.
      expect(
        replaceDollarTypesWithConcrete('Map<int, List<int>>'),
        'Map<int, List<int>>',
      );
      expect(
        replaceDollarTypesWithConcrete('List<Map<int, int>>'),
        'List<Map<int, int>>',
      );
    });

    test('plain characters pass through the else branch verbatim', () {
      // Kills the else-branch mutants on the char loop.
      expect(replaceDollarTypesWithConcrete('List<int>'), 'List<int>');
    });

    test('no-prefix generic base is fully dollar-stripped', () {
      // Kills the baseType.replaceAll('\$', '') arg-swap mutant.
      expect(replaceDollarTypesWithConcrete(r'$A<$B>'), 'A<B>');
    });

    test('comma splitting preserves exact spacing of each argument', () {
      // Kills the remaining comma-branch mutants: the split happens at
      // top-level commas only and each argument keeps its own exact spacing
      // (no trim), e.g. 'Map<$K,$V>' joins back with ',' -> 'Map<K,V>'.
      expect(replaceDollarTypesWithConcrete(r'Map<$K,$V>'), 'Map<K,V>');
      // Regression: a '>' with no matching '<' must NOT enter the generic
      // branch (firstBracket == -1). The inverted-guard mutant crashed here
      // with RangeError on substring(0, -1); pin the master behaviour.
      expect(replaceDollarTypesWithConcrete('a>b'), 'a>b');
      expect(
        replaceDollarTypesWithConcrete('Map<int,List<int>>'),
        'Map<int,List<int>>',
      );
      expect(
        replaceDollarTypesWithConcrete('Map<int , int>'),
        'Map<int , int>',
      );
      expect(
        replaceDollarTypesWithConcrete('List<Map<int,int>>'),
        'List<Map<int,int>>',
      );
      expect(replaceDollarTypesWithConcrete('A<B,C<D,E>>'), 'A<B,C<D,E>>');
    });
  });

  group('helpers.parseListMapFieldType (evaluated, #419)', () {
    test('returns null for a non-list type', () {
      expect(parseListMapFieldType('String'), isNull);
      expect(parseListMapFieldType(r'$Draft'), isNull);
    });

    test('returns null for a list whose element is not a Map', () {
      expect(parseListMapFieldType('List<int>'), isNull);
      expect(parseListMapFieldType('List<String>'), isNull);
    });

    test('parses a bare Map element', () {
      final parsed = parseListMapFieldType('List<Map>');
      expect(parsed, isNotNull);
      expect(parsed!.elementType, 'Map');
      expect(parsed.isNullable, isFalse);
    });

    test('parses a Map<K, V> element and keeps its full text', () {
      final parsed = parseListMapFieldType('List<Map<String, dynamic>>');
      expect(parsed, isNotNull);
      expect(parsed!.elementType, 'Map<String, dynamic>');
      expect(parsed.isNullable, isFalse);
    });

    test('detects list-level nullability', () {
      final parsed = parseListMapFieldType('List<Map<String, int>>?');
      expect(parsed, isNotNull);
      expect(parsed!.isNullable, isTrue);
      expect(parsed.elementType, 'Map<String, int>');
    });

    test('trims surrounding whitespace before parsing', () {
      final parsed = parseListMapFieldType('  List<Map>  ');
      expect(parsed, isNotNull);
      expect(parsed!.elementType, 'Map');
    });

    test('null when List< prefix present but closing > missing', () {
      // Kills the `!startsWith || !endsWith` -> `&&` mutant: only one side fails.
      expect(parseListMapFieldType('List<int'), isNull);
    });

    test('null when trailing > present but List< prefix absent', () {
      // The other single-sided failure of the same guard.
      expect(parseListMapFieldType('Map<String, int>'), isNull);
    });

    test('null when only one of the List<> guards fails', () {
      // Kills the `!startsWith('List<') || !endsWith('>')` -> `&&` mutant:
      // under `&&` a string failing exactly one side would wrongly pass.
      expect(parseListMapFieldType('List<int'), isNull); // no '>'
      expect(parseListMapFieldType('Map<String, int>'), isNull); // no List<
      expect(parseListMapFieldType('int'), isNull); // both fail
      expect(parseListMapFieldType('List'), isNull); // both fail
      expect(parseListMapFieldType('List<Map'), isNull); // no '>', Map arm
      expect(parseListMapFieldType('List<Map<String, int'), isNull);
    });
  });

  group('helpers.fieldCastExpression (evaluated, #419)', () {
    test('non list-map field keeps the plain hard cast', () {
      expect(fieldCastExpression('e', 'String'), 'e as String');
      expect(fieldCastExpression('e', r'$Draft'), r'e as $Draft');
      expect(fieldCastExpression('e', 'List<int>'), 'e as List<int>');
    });

    test('a top-typed target needs no cast (#1152)', () {
      // Every expression is assignable to Object?, so the cast cannot narrow
      // and --fatal-infos reports it as unnecessary_cast.
      expect(fieldCastExpression('e', 'Object?'), 'e');
      expect(fieldCastExpression('e', 'Object'), 'e as Object');
    });

    test('list-map field emits the checked element-wise conversion', () {
      final out = fieldCastExpression('e', 'List<Map<String, dynamic>>');
      expect(out, contains('e is List<Map<String, dynamic>> ? e :'));
      // Fast path returns the value untouched; slow path casts to List<dynamic>.
      expect(out, contains('(e as List<dynamic>). map('));
      expect(out, contains('e is Map<String, dynamic> ? e :'));
      expect(
        out,
        contains('Map<String, dynamic>.from(e as Map<dynamic, dynamic>)'),
      );
      expect(out, endsWith('toList())'));
    });

    test('bare Map element list-map uses the Map element in the guard', () {
      final out = fieldCastExpression('e', 'List<Map>');
      expect(out, contains('e is List<Map> ? e :'));
      expect(out, contains('e is Map ? e : Map.from('));
    });
  });

  group('helpers.enumMemberName (evaluated, #419)', () {
    test('leaves an ordinary name unchanged', () {
      expect(enumMemberName('id'), 'id');
      expect(enumMemberName('title'), 'title');
    });

    test('strips a single leading underscore', () {
      expect(enumMemberName('_private'), 'private');
    });

    test('escapes names colliding with implicit enum members', () {
      expect(enumMemberName('values'), 'values_');
      expect(enumMemberName('index'), 'index_');
      expect(enumMemberName('name'), 'name_');
    });

    test('escapes a stripped name that collides', () {
      expect(enumMemberName('_values'), 'values_');
    });
  });
}
