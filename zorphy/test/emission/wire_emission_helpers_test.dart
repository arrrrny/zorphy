// Paired test for lib/src/emission/wire_emission_helpers.dart
// (AGENTS.md rule 9) — the single authoritative implementations of the `Set`
// wire sort comparator and the `unknownEnumValue` fallback matcher, extracted
// from their verbatim copies in the boundary codec emitter and the polymorphic
// patch emitter (issue #1579).
//
// Pins the canonical rules both emitters must produce:
//   - setSortComparator: enum/orderable-primitive -> '' (default ..sort()),
//     bool -> an explicit comparator (not Comparable), anything else
//     (nested node, type parameter, Uri, …) or a nullable element -> null
//     (keep insertion order, so sorting cannot throw or reorder canonically).
//   - enumFallbackFor: the `unknownEnumValue` fallback matches the enum type's
//     COMPLETE resolved identity (a prefixed `p.E.unknown` matches only `p.E`,
//     never a local `E`); a single trailing `?` is stripped; the v3 `$`
//     generator prefix is the CALLER's normalization (this helper does not
//     strip it — the boundary codec strips it via `_strip`, the patch path
//     carries concrete types and must not gain a `$` strip).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/wire_emission_helpers.dart';

void main() {
  group('setSortComparator', () {
    test('an enum element defaults to sorting (empty comparator)', () {
      expect(setSortComparator('Status', isEnum: true), isEmpty);
    });

    test('the orderable primitives default to sorting', () {
      for (final t in [
        'String',
        'int',
        'double',
        'num',
        'DateTime',
        'Duration',
      ]) {
        expect(setSortComparator(t, isEnum: false), isEmpty, reason: t);
      }
    });

    test('bool gets an explicit comparator (it is not Comparable)', () {
      expect(
        setSortComparator('bool', isEnum: false),
        '(a, b) => (a == true ? 1 : 0) - (b == true ? 1 : 0)',
      );
    });

    test('a non-sortable element keeps insertion order (null)', () {
      for (final t in ['Uri', 'MyNode', 'T', 'Object', 'Uint8List']) {
        expect(setSortComparator(t, isEnum: false), isNull, reason: t);
      }
    });

    test('a nullable element keeps insertion order even when it is an enum', () {
      // The nullability check precedes the enum check: `Status?` must not sort.
      expect(setSortComparator('Status?', isEnum: true), isNull);
      expect(setSortComparator('String?', isEnum: false), isNull);
      expect(setSortComparator('bool?', isEnum: false), isNull);
    });
  });

  group('enumFallbackFor', () {
    test('a null unknownEnumValue has no fallback', () {
      expect(enumFallbackFor(null, 'Status'), isNull);
    });

    test('a fallback with no qualified member does not match', () {
      expect(enumFallbackFor('Unknown', 'Status'), isNull);
    });

    test('a fallback matching the complete enum identity is returned', () {
      expect(enumFallbackFor('Status.unknown', 'Status'), 'Status.unknown');
    });

    test('a single trailing nullable ? is stripped from the enum type', () {
      expect(enumFallbackFor('Status.unknown', 'Status?'), 'Status.unknown');
    });

    test('a prefixed fallback matches only its own prefixed enum', () {
      expect(
        enumFallbackFor('p.Status.unknown', 'p.Status'),
        'p.Status.unknown',
      );
    });

    test('a prefixed fallback never matches a local enum (or vice versa)', () {
      expect(enumFallbackFor('p.Status.unknown', 'Status'), isNull);
      expect(enumFallbackFor('Status.unknown', 'p.Status'), isNull);
    });

    test('a multi-dot qualifier matches on the LAST dot (lastIndexOf)', () {
      expect(enumFallbackFor('a.b.E.unknown', 'a.b.E'), 'a.b.E.unknown');
    });

    test(
      'a leading-dot fallback has an empty qualifier and does not match',
      () {
        expect(enumFallbackFor('.unknown', 'E'), isNull);
      },
    );

    // The helper deliberately does NOT strip the v3 `$` generator prefix — that
    // normalization is the boundary codec's (`_strip`) at the call site, and the
    // patch path carries concrete types and must not gain a `$` strip. These
    // cases pin that contract so the two paths cannot drift.
    test('the helper does not strip the v3 generator dollar prefix (caller '
        'normalization)', () {
      expect(
        enumFallbackFor(r'$Status.unknown', r'$Status'),
        r'$Status.unknown',
      );
      expect(enumFallbackFor(r'$Status.unknown', 'Status'), isNull);
    });
  });
}
