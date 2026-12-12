import 'package:test/test.dart';
import 'package:zorphy/src/canonical_json.dart';

// Feature 824 (specs/824-mutation-ratchet-survivors): pins every surviving mutant of
// lib/src/canonical_json.dart.
//
// The sweep found two survivors on L36, both in the same predicate:
//   `contains(base) || contains(trimmed)` -> `contains(base) && contains(trimmed)`
//   `contains(base) || contains(trimmed)` -> `contains(base) || !(contains(trimmed))`
// The allowlist matches EITHER the container's base name (`List` for
// `List<int>`) or the exact source text (`Map<String, Object?>`), so the true
// cases below pin the or-arm on the base name and the false cases pin the
// exact-text arm as a real membership check, not a negation.

void main() {
  group('hasCanonicalJsonForm (L36)', () {
    test(
      'a parametrized container matches on its base name, not its full text',
      () {
        // `List` is allowlisted, `List<int>` is not in the set: only `||`
        // accepts it, `&&` rejects it.
        expect(hasCanonicalJsonForm('List<int>'), isTrue);
        expect(hasCanonicalJsonForm('Map<String, int>'), isTrue);
        expect(hasCanonicalJsonForm('Iterable<Object?>'), isTrue);
      },
    );

    test('the exact allowlisted source text matches', () {
      expect(hasCanonicalJsonForm('Map<String, Object?>'), isTrue);
      expect(hasCanonicalJsonForm('String'), isTrue);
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
      expect(hasCanonicalJsonForm('List<Map<String, Object?>>'), isTrue);
      expect(hasCanonicalJsonForm('Iterable<List<int>>'), isTrue);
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
      expect(hasCanonicalJsonForm('DateTime'), isFalse);
      expect(hasCanonicalJsonForm('void'), isFalse);
      expect(hasCanonicalJsonForm(''), isFalse);
      // `dynamic` has no canonical JSON form: its value can be anything,
      // including a non-encodable instance, so an intent payload typed
      // `dynamic` cannot be hashed deterministically (#1024, fleet ZFA011).
      expect(hasCanonicalJsonForm('dynamic'), isFalse);
    });
  });
}
