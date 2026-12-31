---
feature: 1560-iso-calendar-guard
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1560: compact+time and signed-year ISO calendar in `_hasValidIsoCalendar`

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | out-of-range day/time components in compact+time (`20200142T120000Z`) and signed-year (`+002020-01-42`) forms are `FieldViolation`s, never silently normalized | #1560 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| R2 | out-of-range timezone offsets (`+24:00`) are violations, while valid compact+time and signed-year dates still parse on both `asDateTime` and `mapKey<DateTime>` | #1560 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | one anchored grammar validates month/day (incl. leap years), hour/minute/second, and offset hour/minute bounds, failing closed on unmatched strings | #1560 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| N2 | the wire capability matrix and patch-wire runtime callers stay green for `DateTime` boundary fields | #1560 | unit | DONE | `zorphy/test/release/wire_capability_matrix_test.dart`, `zorphy/test/runtime/patch_wire_evaluated_test.dart` |
