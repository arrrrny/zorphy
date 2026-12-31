# TDD Test List — 1560: compact+time and signed-year ISO calendar in `_hasValidIsoCalendar`

Feature: `_hasValidIsoCalendar` returned `true` for any string its matchers did
not fully recognize (unanchored, no timezone/fraction handling)
(#1560). Fix in `zorphy_annotation/lib/src/patch_wire/wire_value.dart`.

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | compact+time ISO calendar dates validate | `zorphy_annotation/test/patch_wire/wire_value_test.dart` (group `G13 compact+time and signed-year ISO calendar validation (#1560)`) | DONE |
| 2 | signed-year ISO calendar dates validate | `zorphy_annotation/test/patch_wire/wire_value_test.dart` | DONE |
| 3 | malformed calendar strings are rejected (no more silent `true`) | `zorphy_annotation/test/patch_wire/wire_value_test.dart` | DONE |
| 4 | timezone/fraction forms handled per the anchored matcher | `zorphy_annotation/test/patch_wire/wire_value_test.dart` | DONE |

## Not covered by a test, and why

- None — the ISO calendar validation contract is asserted by the paired wire_value suite.