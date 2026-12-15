import 'package:test/test.dart';
import 'package:zorphy/src/utils/string_utils.dart';

/// Pairs with `lib/src/utils/string_utils.dart` (AGENTS.md §3.9, issue #1118).
///
/// These helpers are shared by the parser, the AST helpers, the CLI and the
/// emitters, so their edge cases are the whole contract.
void main() {
  group('splitTopLevel', () {
    test('splits plain commas and keeps segments verbatim', () {
      expect(splitTopLevel('A, B , C'), ['A', ' B ', ' C']);
    });

    test('ignores commas nested in angle, round and square brackets', () {
      expect(splitTopLevel('A, B<C, D>'), ['A', ' B<C, D>']);
      expect(splitTopLevel('f(a, b), g'), ['f(a, b)', ' g']);
      expect(splitTopLevel('List<int, String>, Map<K, V>'), [
        'List<int, String>',
        ' Map<K, V>',
      ]);
    });

    test('keeps empty segments', () {
      expect(splitTopLevel('A,,B'), ['A', '', 'B']);
      expect(splitTopLevel(','), ['']);
    });

    test('an empty input yields no segment', () {
      expect(splitTopLevel(''), isEmpty);
    });

    test('a trailing comma is not a trailing segment', () {
      expect(splitTopLevel('A,'), ['A']);
    });
  });

  group('dartStringLiteral', () {
    test('quotes the value', () {
      expect(dartStringLiteral('hello'), "'hello'");
    });

    test('escapes backslash, quote and dollar', () {
      expect(dartStringLiteral(r'a\b'), r"'a\\b'");
      expect(dartStringLiteral("it's"), r"'it\'s'");
      expect(dartStringLiteral(r'$price'), r"'\$price'");
      expect(dartStringLiteral(r'$$all'), r"'\$\$all'");
    });

    test('does not escape a double quote inside a single-quoted literal', () {
      expect(dartStringLiteral('say "hi"'), '\'say "hi"\'');
    });
  });

  group('dartStringContents', () {
    test('escapes contents without adding quotes', () {
      expect(dartStringContents(r'a\b'), r'a\\b');
      expect(dartStringContents(r'$x'), r'\$x');
    });

    test('is the body of dartStringLiteral', () {
      expect(dartStringLiteral('x'), "'${dartStringContents('x')}'");
    });
  });
}
