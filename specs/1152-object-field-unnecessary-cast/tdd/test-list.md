---
feature: 1152-object-field-unnecessary-cast
branch: fix/issue-1152
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: e09540d5
updated_at: e09540d5
suite_baseline: green
---
# Test List — 1152: no `as Object?` cast on a widened `Object?` field

Backfilled from `tdd/cycle-log.md` (issue #392, scope B). The write paths cast
a widened value back to a field's declared type; when that type IS the top type
the cast narrows nothing, and the emitted code trips `unnecessary_cast`.

## Acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | An entity `Object?` field emits no `as Object?` in its lens setter, `copyWith` carrier or descriptor write bridge | cycle 1 | example | DONE | `test/emission/issue_1152_object_field_unnecessary_cast_test.dart` |
| A2 | A subtype-only `Object?` field and an `Object?` principal key omit the cast too | cycle 1 | example | DONE | `test/emission/issue_1152_object_field_unnecessary_cast_test.dart` |
| A3 | The composed entity part analyzes clean under `dart analyze --fatal-infos` (no `unnecessary_cast`) | cycle 1 | gate | DONE | `test/emission/issue_1152_object_field_unnecessary_cast_test.dart` |
| A4 | The intent `copyWith` carrier omits the cast | cycle 2 | example | DONE | `test/emission/intent_emitter/class_members_copy_with_test.dart` |
| A5 | `fieldCastExpression` leaves a top-typed target uncast | cycle 2 | example | DONE | `test/runtime/helpers_evaluated_test.dart` |
| A6 | The wire-capability matrix stays green across the cast change | cycle 1 | characterization | BASELINE | `test/release/wire_capability_matrix_test.dart` |

## Notes

- A1–A5 are the assertions the cycle log records as RED then GREEN; A6 is the
  neighbouring oracle re-run green, recorded as BASELINE rather than claimed
  as a new assertion.
