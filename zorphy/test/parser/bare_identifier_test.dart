import 'package:test/test.dart';
import 'package:zorphy/src/parser/bare_identifier.dart';

/// The predicate is its own file so its boundaries can be pinned directly.
///
/// As `RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$')` inside the resolver it was six
/// equivalent mutants (AGENTS.md rule 14): each one widened a character class to
/// accept a character no Dart field can be named, so no fixture could tell the
/// mutant from the original and the sweep could never close on
/// `hierarchy_resolver.dart`. Every case below exists to kill one specific
/// boundary — the accepted set proves the range is not too narrow, the rejected
/// set proves it is not too wide, and each rejected character sits just outside
/// exactly one of the four ranges.
void main() {
  group('isBareIdentifier accepts a single Dart identifier', () {
    for (final String text in <String>[
      'a', // the lowest lowercase unit
      'z', // the highest lowercase unit
      'A', // the lowest uppercase unit
      'Z', // the highest uppercase unit
      '_', // underscore alone
      r'$', // dollar alone (the spec's spelling of every archetype)
      'a1', // a digit is a legal part
      'a0', // the lowest digit
      'a9', // the highest digit
      '_x', // underscore-prefixed
      r'$x', // dollar-prefixed
      r'a$', // dollar as a part, not only a start
      'a_', // underscore as a part
      'aZ9_', // mixed
    ]) {
      test('accepts "$text"', () {
        expect(isBareIdentifier(text), isTrue);
      });
    }

    for (final String text in <String>[
      '', // empty has no start unit
      '0', // a digit cannot start an identifier
      '9',
      '1a', // …which is exactly what makes the scan start at index 1
      'a+b', // `+` is neither a start nor a part
      'a.b', // a qualifier is the resolver's other branch, not a bare name
      'a-b',
      'a:b',
      'a/b',
      ' a', // leading space survives no trim here
      'a ', // trailing space
      '{', // one past 'z'
      'a{', // …and one past 'z' as a part
      '[', // between 'Z' and 'a'
      'a[',
      'a*', // an operator the widened class would have accepted
    ]) {
      test('rejects "${text.isEmpty ? '<empty>' : text}"', () {
        expect(isBareIdentifier(text), isFalse);
      });
    }

    test('a single character is scanned once, not twice', () {
      // A loop bound of `index <= text.length` reads one unit past the end and
      // throws instead of answering; one character is the shortest input that
      // reaches it.
      expect(isBareIdentifier('a'), isTrue);
    });

    test('a two-character identifier completes its scan', () {
      // A decrementing index never terminates on two characters.
      expect(isBareIdentifier('ab'), isTrue);
    });
  });

  // The pattern moved here from the resolver with the pattern itself: a
  // `$`-prefixed archetype reference in CALL or member position is a default
  // the generated class cannot prove resolves.
  group('archetypeMemberReference', () {
    // Two kinds of assertion, both load-bearing:
    //
    // * the **pattern's own text**, because a character swap inside a regex is
    //   invisible to a behaviour test — `[A-Za-z_]` -> `[A-Za+z_]`, `\*<` ->
    //   `/<` and `\*?` -> `/?` all still match the same inputs, so the sweep
    //   reported them as three survivors of `mutation_gate_shards (1)` on
    //   #826. Pinning the text kills them without excluding the file (AGENTS
    //   rule 8);
    // * the **behaviour** the emitters rely on, so the pattern cannot be
    //   retyped into something that matches the wrong shape.
    test('the pattern text is pinned character for character', () {
      expect(
        archetypeMemberReference.pattern,
        r'\$[A-Za-z_]\w*(\s*<[^;]*?>)?\s*[.(]',
      );
    });

    test(r'matches a $-prefixed archetype followed by a call or a member', () {
      for (final code in <String>[
        r'$Child(1)',
        r'$Child.fromTrusted(1)',
        r'$Child.fallback',
        r'$Child<int>(1)',
        r'  $Child(1)  ',
      ]) {
        expect(
          archetypeMemberReference.hasMatch(code),
          isTrue,
          reason: 'the emitter must refuse to splice `$code` as a default',
        );
      }
    });

    test('does not match a type position, a bare identifier or another '
        "type's static", () {
      for (final code in <String>[
        r'const <$Child>[]',
        'fallback',
        'Tier.pro',
        r'Child(1)',
      ]) {
        expect(
          archetypeMemberReference.hasMatch(code),
          isFalse,
          reason: '`$code` resolves in the generated class, so it is allowed',
        );
      }
    });

    test(
      r'a $-prefixed type name must be followed by a member, not a space',
      () {
        expect(archetypeMemberReference.hasMatch(r'$Child []'), isFalse);
        expect(archetypeMemberReference.hasMatch(r'$Child[]'), isFalse);
      },
    );
  });
}
