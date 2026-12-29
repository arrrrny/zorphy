// Paired test for lib/src/helpers/type_text.dart — issue #1440.
//
// `replaceDollarTypesWithConcrete` found the generic with `indexOf('<')` /
// `lastIndexOf('>')` and spliced the args between them, so a Record or Function
// group containing `<...>` was truncated (`($Foo<int>, $Bar)` -> `(Foo<int>`).
// The fix scans bracket-depth-aware so a parenthesized group is a leaf and the
// dollar strip preserves the surrounding Record/Function syntax.

import 'package:test/test.dart';
import 'package:zorphy/src/helpers.dart';

void main() {
  group(
    'replaceDollarTypesWithConcrete records and functions (issue #1440)',
    () {
      test('a Record with a generic argument is not truncated', () {
        // Was broken before the fix: `(Foo<int>`.
        expect(
          replaceDollarTypesWithConcrete(r'($Foo<int>, $Bar)'),
          '(Foo<int>, Bar)',
        );
      });

      test('a named Record is preserved with its dollar-stripped fields', () {
        expect(
          replaceDollarTypesWithConcrete(r'({$Foo<int> a, $Bar b})'),
          '({Foo<int> a, Bar b})',
        );
      });

      test('a generic Function type is preserved', () {
        expect(
          replaceDollarTypesWithConcrete(r'void Function($Foo<int> x)'),
          'void Function(Foo<int> x)',
        );
      });

      test('a nullable Record keeps its structure and nullability', () {
        expect(
          replaceDollarTypesWithConcrete(r'($Foo<int>?, $Bar?)?'),
          '(Foo<int>?, Bar?)?',
        );
      });
    },
  );

  group(
    'replaceDollarTypesWithConcrete generic controls (issue #1440 regression)',
    () {
      test('plain generics still dollar-strip and reconstruct', () {
        expect(replaceDollarTypesWithConcrete(r'$DraftA'), 'DraftA');
        expect(
          replaceDollarTypesWithConcrete(r'Map<String, $Child>'),
          'Map<String, Child>',
        );
        expect(
          replaceDollarTypesWithConcrete(r'List<List<$Item>>'),
          'List<List<Item>>',
        );
        expect(
          replaceDollarTypesWithConcrete(r'foo.$Outer<$Inner>'),
          'foo.Outer<Inner>',
        );
        expect(
          replaceDollarTypesWithConcrete(r'Map<$K, List<$V>>'),
          'Map<K, List<V>>',
        );
        expect(
          replaceDollarTypesWithConcrete(r'Map<String, Map<$A, $B>>'),
          'Map<String, Map<A, B>>',
        );
      });

      test('a `>` with no matching `<` is not a generic', () {
        expect(replaceDollarTypesWithConcrete('a>b'), 'a>b');
        expect(replaceDollarTypesWithConcrete('a>b<c'), 'a>b<c');
      });

      test('spaces and nested generics are preserved', () {
        expect(
          replaceDollarTypesWithConcrete('Map<int,List<int>>'),
          'Map<int,List<int>>',
        );
        expect(
          replaceDollarTypesWithConcrete('Map<int , int>'),
          'Map<int , int>',
        );
        expect(replaceDollarTypesWithConcrete('A<B,C<D,E>>'), 'A<B,C<D,E>>');
      });

      test('a Record inside a generic argument keeps its own syntax', () {
        // The arg splitter must not split the record's comma.
        expect(
          replaceDollarTypesWithConcrete(r'Map<String, ($Foo<int>, $Bar)>'),
          'Map<String, (Foo<int>, Bar)>',
        );
      });
    },
  );
}
