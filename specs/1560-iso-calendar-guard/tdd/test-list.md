# TDD Test List — 1560: compact+time and signed-year ISO calendar guard

Feature: `_hasValidIsoCalendar` validates the calendar components of compact
dates and extended dates (and signed years / timezone offsets) so
out-of-range days/months/offsets are violations rather than normalized, while
valid extended and compact dates still parse. RED evidence for each cycle
lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy_annotation/test/patch_wire/wire_value_test.dart`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | Out-of-range calendar components are rejected: extended date, compact date day, compact date month, extended components and offsets stay rejected | `rejects out-of-range calendar components and bad values`, `an out-of-range calendar day in an extended date is a violation`, `an out-of-range day in a compact date is a violation`, `an out-of-range month in a compact date is a violation`, `out-of-range extended components and offsets stay rejected` | COMPLETE |
| 2 | Timezone offsets: an out-of-range offset is a violation, not normalized | `an out-of-range timezone offset is a violation, not normalized` | COMPLETE |
| 3 | Guards: a valid extended and compact date key still parses | `a valid extended and compact date key still parse (guards)` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of `_hasValidIsoCalendar`.** The file is graded by
  the merge gate; this PR extends the component/offsets assertions, not its
  scope.