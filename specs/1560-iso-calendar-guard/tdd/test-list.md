# TDD Test List — 1560: compact+time and signed-year ISO calendar guard

Feature: `_hasValidIsoCalendar` in `zorphy_annotation/lib/src/patch_wire/wire_value.dart`
owns one anchored grammar for every ISO-8601 spelling `DateTime.tryParse`
accepts (signed/unsigned 4–6 digit years, extended and compact, optional time
with fraction, `Z`/`±HH`/`±HHMM`/`±HH:MM` offsets, `[T ]` separator), validates
every component (month/day incl. leap years, hour 0–23, minute/second 0–59,
offset hour 0–23 / minute 0–59) and fails closed on anything it does not fully
match, so out-of-range components and offsets are violations, not
`DateTime.tryParse` normalizations. RED evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | An out-of-range day in compact+time (`20200142T120000Z`) is a violation, not normalized | `zorphy_annotation/test/patch_wire/wire_value_test.dart` | COMPLETE |
| 2 | An out-of-range timezone offset (`2020-01-01T00:00:00+24:00`) is a violation, not normalized | `zorphy_annotation/test/patch_wire/wire_value_test.dart` | COMPLETE |
| 3 | Valid compact+time and signed-year dates still parse on both the `asDateTime` and `mapKey<DateTime>` paths | `zorphy_annotation/test/patch_wire/wire_value_test.dart` | COMPLETE |
| 4 | Out-of-range extended components and offsets stay rejected | `zorphy_annotation/test/patch_wire/wire_value_test.dart` | COMPLETE |
| 5 | Blast-radius suites (matrix, wire evaluated/primitives, annotation review fixes) stay green | `zorphy/test/release/wire_capability_matrix_test.dart`, `zorphy/test/runtime/patch_wire_evaluated_test.dart`, `zorphy/test/runtime/patch_wire_primitives_evaluated_test.dart`, `zorphy_annotation/test/patch_wire_review_fixes_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: cycle 1 RED — the four G13 tests failed against the
unfixed matcher (`Expected: null / Actual: <normalized DateTime>`); GREEN
(+30 on the file, +53/+11 blast radius) after the anchored grammar landed,
with a 111-string battery and a 13,500-case fuzz showing 0 grammar gaps /
0 wideners.

## Not in this PR (named, not silently dropped)

- The line-scoped mutation sweep — the cycle-log notes `zmutation_gate` was not
  installed on that host and records the manual offset-bounds kill and the
  fuzz-based equivalence argument; the merge gate owns the sweep.