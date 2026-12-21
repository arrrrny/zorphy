# TDD Test List — 1229: harden `Filter.matches`

Feature: `ZorphyFilter.matches` read fields through a bare `!` null check,
compared operands of unrelated runtime types, and compared collections with
identity equality. `zorphy_annotation/lib/src/query/filter.dart` now reads
through a descriptor getter guard, refuses incomparable operands, and compares
collections structurally.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A getter-less field throws `StateError` naming the field instead of a null-check `TypeError` (`Eq`) | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 2 | A getter-less field through `Nested`/`Has` throws the same named `StateError` | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 3 | `Gt` against a mismatched comparable (`int`/`String`, `String`/`num`, `DateTime`/`num`) answers false instead of throwing | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 4 | `Gt` compares a `Comparable` subclass against its base | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 5 | `Eq`/`Neq`/`InList` compare equal-content `List`/`Set` instances structurally | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 6 | `Eq` on maps whose keys differ but values match is false | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 7 | Independently built cyclic collections terminate (a re-entered pair is assumed equal) | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 8 | A shared-structure diamond is memoized (passes in the GREEN step; excluded from the RED run because it degrades to 2^depth comparisons before the fix) | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 9 | `Contains` compares `Iterable` elements with deep equality | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 10 | `Eq`/`InList` keep `double.nan` unequal to itself | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 11 | Every `toJson` returns `Map<String, Object?>` | `zorphy_annotation/test/query/filter_test.dart` | DONE |
| 12 | The generated query predicates evaluate through the hardened filter | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |

## Not covered by a test, and why

- Nothing outstanding: the GREEN slice also re-ran
  `zorphy_annotation/test/zorphy_query_predicates_test.dart`,
  `zorphy_annotation/test/zorphy_nested_filter_test.dart`,
  `zorphy_annotation/test/zorphy_field_test.dart`,
  `zorphy_annotation/test/api_summary_golden_test.dart` and
  `zorphy/test/api/api_summary_golden_test.dart` (see `tdd/cycle-log.md`).
