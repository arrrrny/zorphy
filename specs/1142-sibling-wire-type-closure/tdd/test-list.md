---
feature: 1142-sibling-wire-type-closure
branch: fix/issue-1142
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: 05f78436
updated_at: 05f78436
suite_baseline: green
---
# Test List — 1142: a sibling-declared wire type is classified as a nested node

Backfilled from `tdd/cycle-log.md` (issue #392, scope B). The closure the
shared-part builder walks is three cycles of the same defect: what counts as
reachable determines whether a field type is a nested node (and gets the
generated `toWire`/`fromWire` pair) or an `InvalidType` that silently encodes the
live object.

## Acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | A wire type declared in a sibling library and reached ONLY through an `export 'src/...'` barrel is in the resolved closure, so its archetype is an IR node | cycle 1 | example | DONE | `test/generation/issue_1142_sibling_wire_round_trip_test.dart` |
| A2 | The field typed by that sibling type emits the nested `toWire`/`fromWire` pair rather than the boundary scalar path | cycle 1 | example | DONE | `test/generation/issue_1142_sibling_wire_round_trip_test.dart` |
| A3 | The encoded map survives `jsonEncode` and decodes back to an equal value through the generated `fromWire` | cycle 2 | example | DONE | `test/generation/issue_1142_sibling_wire_round_trip_test.dart` |
| A4 | A hidden or shadowed same-named archetype in another library does not reclassify an unrelated field: only addressable node names reach the classifier | cycle 3 | example | DONE | `test/emission/shared_part_builder_test.dart` |
| A5 | The closure walk terminates and its cache keys stay stable across a rebuild | characterization | BASELINE | `test/parser/shared_part_builder_cache_test.dart` |
| A6 | The emitted part stays `dart format`-clean after the closure changes | characterization | BASELINE | `test/emission/shared_part_builder_format_test.dart` |

## Notes

- A1–A4 are the cycles that changed behaviour; A5–A6 are the neighbouring
  suites re-run green in the cycle log, recorded as BASELINE rather than claimed
  as new assertions.
