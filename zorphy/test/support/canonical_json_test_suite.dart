import 'package:test/test.dart';
import 'package:zorphy/src/canonical_json.dart';

/// The `canonical_json.dart` behaviour suite, shared by its two registered
/// homes: the mirrored pair `test/canonical_json_test.dart` (AGENTS.md rule 9)
/// and `test/runtime/canonical_json_survivors_test.dart` (the mutation sweep's
/// test target). One body, two entrypoints, so the pair and the sweep can never
/// disagree about what the source does — the same shape
/// `test/support/project_validator_test_suite.dart` uses.
void canonicalJsonTests() {
  // Feature 824 (specs/824-mutation-ratchet-survivors): pins every surviving
  // mutant of lib/src/canonical_json.dart.
  //
  // The sweep found two survivors on L36, both in the same predicate:
  //   `contains(base) || contains(trimmed)` -> `contains(base) && contains(trimmed)`
  //   `contains(base) || contains(trimmed)` -> `contains(base) || !(contains(trimmed))`
  // The allowlist matches EITHER the container's base name (`List` for
  // `List<int>`) or the exact source text (`Map<String, Object?>`), so the true
  // cases below pin the or-arm on the base name and the false cases pin the
  // exact-text arm as a real membership check, not a negation.
  group('hasCanonicalJsonForm (L36)', () {
    test('a parametrized container matches on its base name, not its full text', () {
      // `List` is allowlisted, `List<int>` is not in the set: only `||`
      // accepts it, `&&` rejects it.
      expect(hasCanonicalJsonForm('List<int>'), isTrue);
      expect(hasCanonicalJsonForm('Map<String, int>'), isTrue);
      // `Iterable` is rejected outright (no Iterable wire shape — the resolver
      // rejects it too), while `List` stays allowed (finding on #1453).
      expect(hasCanonicalJsonForm('Iterable<Object?>'), isFalse);
    });

    test(
      'Iterable is rejected while List<DateTime> is allowed (finding on #1453)',
      () {
        expect(hasCanonicalJsonForm('List<DateTime>'), isTrue);
        expect(hasCanonicalJsonForm('Iterable<DateTime>'), isFalse);
      },
    );

    test('the exact allowlisted source text matches', () {
      expect(hasCanonicalJsonForm('Map<String, Object?>'), isTrue);
      expect(hasCanonicalJsonForm('String'), isTrue);
      expect(hasCanonicalJsonForm('DateTime'), isTrue);
      expect(hasCanonicalJsonForm('Map<Object, Object?>'), isTrue);
      // `Object?` is the JSON VALUE type: legal as a type argument, rejected
      // as the intent field's own type (it constrains nothing, exactly like
      // `dynamic`).
      expect(hasCanonicalJsonForm('List<Object?>'), isTrue);
      expect(hasCanonicalJsonForm('Object?'), isFalse);
    });

    test('the check recurses into type arguments (#1032 review)', () {
      expect(hasCanonicalJsonForm('List<dynamic>'), isFalse);
      expect(hasCanonicalJsonForm('Map<String, dynamic>'), isFalse);
      expect(hasCanonicalJsonForm('Map<int, String>'), isFalse);
      expect(hasCanonicalJsonForm('List<Map<String, Object?>>'), isFalse);
      expect(hasCanonicalJsonForm('Iterable<List<int>>'), isFalse);
      expect(hasCanonicalJsonForm('Map<String, List<int>>'), isFalse);
      expect(hasCanonicalJsonForm('List'), isFalse);
      expect(hasCanonicalJsonForm('Map'), isFalse);
      expect(hasCanonicalJsonForm('List'), isFalse);
      expect(hasCanonicalJsonForm('Map'), isFalse);
    });

    test('whitespace and generic arguments are normalized before matching', () {
      expect(hasCanonicalJsonForm('  List < int > '), isTrue);
      expect(hasCanonicalJsonForm(' int '), isTrue);
    });

    test('a non-canonical type is rejected, never negated into acceptance', () {
      // The second survivor negates the exact-text arm (`|| !contains(trimmed)`),
      // which turns every REJECTED type into an accepted one.
      expect(hasCanonicalJsonForm('void'), isFalse);
      expect(hasCanonicalJsonForm(''), isFalse);
      // `dynamic` has no canonical JSON form: its value can be anything,
      // including a non-encodable instance, so an intent payload typed
      // `dynamic` cannot be hashed deterministically (#1024, fleet ZFA011).
      expect(hasCanonicalJsonForm('dynamic'), isFalse);
    });
  });

  // Mutation survivors, batch 2. The depth counter in `splitTypeArguments` is
  // UNOBSERVABLE through `hasCanonicalJsonForm`: a `(`/`[` argument is never
  // canonical, so a wrong depth count there leaves the predicate's answer
  // alone (3,316 fuzzed inputs over the depth alphabet agreed exactly). The
  // seam is asserted directly instead — never an exclusion.
  group('splitTypeArguments depth tracking (batch 2)', () {
    test('splits on top-level commas only', () {
      expect(splitTypeArguments('A, B<C, D>'), ['A', ' B<C, D>']);
      // The seam receives the text INSIDE the outer `<...>`, exactly what
      // `hasCanonicalJsonForm` passes it.
      expect(splitTypeArguments('String, List<int>'), ['String', ' List<int>']);
    });

    test('a closed generic returns the depth to zero', () {
      // The `>` arm decrements: without it the comma after `List<int>` is read
      // as nested and the two arguments fuse into one.
      expect(splitTypeArguments('List<int>, String'), ['List<int>', ' String']);
      expect(splitTypeArguments('Map<String, int>, bool'), [
        'Map<String, int>',
        ' bool',
      ]);
    });

    test('a parenthesised argument is one component', () {
      // `(` increments and `)` decrements. Losing either arm splits the
      // function type at its own comma.
      expect(splitTypeArguments('void Function(int, String), int'), [
        'void Function(int, String)',
        ' int',
      ]);
      expect(splitTypeArguments('(int, String), bool'), [
        '(int, String)',
        ' bool',
      ]);
    });

    test('a bracketed argument is one component', () {
      expect(splitTypeArguments('a[b, c], d'), ['a[b, c]', ' d']);
    });

    test(
      'an empty input has no components and a trailing comma adds no blank',
      () {
        expect(splitTypeArguments(''), isEmpty);
        expect(splitTypeArguments('A,'), ['A']);
        expect(splitTypeArguments('A'), ['A']);
      },
    );
  });

  // #1568: hasCanonicalJsonForm must require the closing '>'. An unclosed
  // generic (`List<int`) previously satisfied the `open >= 0` branch and was
  // accepted as canonical; the fix rejects any generic whose text does not
  // end with '>'.
  group('unclosed generics are not canonical (#1568)', () {
    test('an unclosed List/Map is rejected, never accepted', () {
      expect(hasCanonicalJsonForm('List<int'), isFalse);
      expect(hasCanonicalJsonForm('Map<String, int'), isFalse);
      expect(hasCanonicalJsonForm('List<DateTime'), isFalse);
    });
  });
}
