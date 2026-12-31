# TDD Test List — 1560: ISO calendar guard (compact+time and signed year)

Feature: `_hasValidIsoCalendar` in `zorphy_annotation/lib/src/patch_wire/wire_value.dart`
rejects any string its matchers do not fully recognize (no more
`match == null → return true`) and handles compact+time and signed years (#1560).

Backfilled from `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Compact+time ISO calendar forms validate | `zorphy_annotation/test/patch_wire/wire_value_test.dart` (group `G13 compact+time and signed-year ISO calendar validation (#1560)`) | DONE |
| 2 | Signed-year ISO calendar forms validate | `zorphy_annotation/test/patch_wire/wire_value_test.dart` (same group) | DONE |
| 3 | An unrecognizable calendar string now returns `false` instead of `true` | `zorphy_annotation/test/patch_wire/wire_value_test.dart` (same group) | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the matcher and anchoring cycles.

## Verification commands

- Single test: `dart test -n "<name>" <file>` (from `zorphy_annotation`)