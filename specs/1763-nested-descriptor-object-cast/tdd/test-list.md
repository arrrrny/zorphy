---
feature: 1763-nested-descriptor-object-cast
branch: fix/issue-1763
loop: inside-out (RED-then-GREEN, 2 cycles)
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: e1b9fa7c
updated_at: e1b9fa7c
suite_baseline: green
---
# Test List — 1763: nested descriptor writes stop emitting `value as Object?` for `Object?` leaves

Implements #1763 (PR #1764): `zorphy/lib/src/emission/entity_descriptor_generator.dart`
`_nestedChainSet` now emits `helpers.narrowingCast('value', leafType)` instead of
`'value as $leafType'`, so a nested leaf typed `Object?` omits the redundant
cast that `dart analyze --fatal-infos` rejected as `unnecessary_cast` on the
generated part. The flat path (#1152) and the nested index writer
(`indexes_class.dart:254`) already used `narrowingCast`; this closes the last
sibling. See `tdd/cycle-log.md` for the RED/GREEN record.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | A nested `Object?` leaf reachable through `/parent/customFields` omits the redundant `value as Object?` cast (the `unnecessary_cast` #1763 reports on the generated part) | #1763 | bug-fix | DONE | `zorphy/test/emission/entity_descriptor_generator_test.dart` group `nested Object? leaf cast (#1763)` → `a nested Object? leaf omits the redundant cast` |
| A2 | A nested non-nullable `Object` leaf retains its narrowing cast (the fix must not over-apply) | #1763 | bug-fix | DONE | same file/group → `a nested non-nullable Object leaf retains its cast` |
| A3 | A nested `String` leaf retains its ordinary narrowing cast (same over-application control) | #1763 | bug-fix | DONE | same file/group → `a nested String leaf retains its narrowing cast` |
| V1 | The nested write bridge routes through `helpers.narrowingCast`, matching the flat path (#1152) and the index writer (`indexes_class.dart:254`) | #1763 | bug-fix | DONE | `zorphy/lib/src/emission/entity_descriptor_generator.dart` `_nestedChainSet` + the A1–A3 tests above |
| V2 | The backfill gate is green: this `tdd/test-list.md` present (every `specs/*/` needs one) | #392, #1763 | gate | DONE | `zorphy/test/release/tdd_backfill_completeness_test.dart` → `every specs/*/ carries a tdd/test-list.md` |

## Out of scope

- Analyzer 13 compatibility (retired on the v3 line; #142 NFR-3).
- Generated `.zorphy.dart` / goldens: the fix is emitter-side, no checked-in golden
  contains the old `value as Object?` pattern (verified by grep in the cycle-log).

## Verification commands

- Gate: `cd zorphy && dart test -j 2 test/release/tdd_backfill_completeness_test.dart`
- Finding tests: `cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart`
- Analyze/format on touched paths: `cd zorphy && dart analyze --fatal-warnings` and
  `dart format --output=none --set-exit-if-changed` on the emitter + its test.