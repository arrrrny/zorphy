// Paired test for lib/src/ast/type_ref.dart — issue #1440.
//
// `referType` decomposed the first `<...>` pair with `indexOf('<')` /
// `lastIndexOf('>')` without checking bracket depth or whether the `>` closed
// the string, so any Dart 3 Record or generic Function type was truncated into
// syntactically invalid Dart (`(List<int>, String)` -> `(List<int>`).
// The fix decomposes only a trailing top-level generic and treats parenthesized
// Record/Function groups as leaf symbols emitted verbatim.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/ast/type_ref.dart';

String _reference(TypeReference reference) =>
    reference.accept(DartEmitter()).toString();

void main() {
  group('referType records and functions (issue #1440)', () {
    test('a positional Record type is emitted whole, not truncated', () {
      final reference = referType('(List<int>, String)');

      expect(reference.symbol, '(List<int>, String)');
      expect(reference.types, isEmpty);
      expect(_reference(reference), '(List<int>, String)');
    });

    test('a named Record type is emitted whole, not truncated', () {
      final reference = referType('({List<int> a, String b})');

      expect(_reference(reference), '({List<int> a, String b})');
    });

    test('a generic Function type is emitted whole, not truncated', () {
      final reference = referType('void Function(List<int> x)');

      expect(reference.symbol, 'void Function(List<int> x)');
      expect(reference.types, isEmpty);
      expect(_reference(reference), 'void Function(List<int> x)');
    });

    test(
      'a named Record with a generic list and a count field is emitted whole',
      () {
        // The issue's exact example shape: ({List<Tag> tags, int count}).
        expect(
          _reference(referType('({List<int> tags, int count})')),
          '({List<int> tags, int count})',
        );
        expect(
          _reference(referType('({List<Tag> tags, int count})')),
          '({List<Tag> tags, int count})',
        );
      },
    );

    test('a nullable Record with a generic inside is emitted whole', () {
      // Was broken before the fix: the nullable suffix made the splitter take
      // the `(List<int>` prefix and drop `, String)?`.
      expect(
        _reference(referType('(List<int>, String)?')),
        '(List<int>, String)?',
      );
    });

    test('nullable record and function variants round-trip', () {
      expect(_reference(referType('(int?, String?)?')), '(int?, String?)?');
      expect(
        _reference(referType('void Function(List<int>? x)?')),
        'void Function(List<int>? x)?',
      );
    });

    test('a Record nested as a type argument is a leaf, not truncated', () {
      final reference = referType('Map<String, (int, String)>');

      expect(reference.symbol, 'Map');
      expect(reference.types, hasLength(2));
      expect(reference.types.first.symbol, 'String');
      // The record argument stays intact (its own `<`/`>` are inside parens).
      expect((reference.types[1] as TypeReference).symbol, '(int, String)');
      expect(_reference(reference), 'Map<String,(int, String)>');
    });
  });

  group('referType generic controls (issue #1440 regression)', () {
    test('a trailing top-level generic still decomposes', () {
      final reference = referType('Map<String, int>');

      expect(reference.symbol, 'Map');
      expect(reference.types.map((t) => t.symbol), ['String', 'int']);
      expect(_reference(reference), 'Map<String,int>');
    });

    test('nested generics still decompose recursively', () {
      final reference = referType('Map<String, List<Map<int, bool>>>');

      expect(reference.symbol, 'Map');
      expect(reference.types, hasLength(2));
      expect(_reference(reference), 'Map<String,List<Map<int,bool>>>');
    });

    test('a bare type is still a leaf', () {
      expect(_reference(referType('String')), 'String');
      expect(_reference(referType(r'$Name')), r'$Name');
    });
  });
}
