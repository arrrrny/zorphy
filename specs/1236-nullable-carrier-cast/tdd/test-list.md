# TDD Test List — 1236: nullable `copyWith` carrier emits `as T?`

Backfilled from `tdd/cycle-log.md` (issue #1243). Every row below is a behavior
the cycle log records RED-then-GREEN; the failing command and output for each
cycle live in the cycle log.

Feature: the shared patch's `apply` writes every field through
`PatchValue.valueOrNull` (already `V?`) into the target's `copyWith`. For a
NULLABLE declared type the cast cannot narrow, and the `copyWith` parameter is
the `Object?` sentinel, so the carrier cast is dropped when the target is
nullable and equal to the carrier type; it is kept otherwise, because a leaf
that covariant-narrows an inherited nullable field still needs the narrowing
cast. `dart analyze --fatal-infos` rejects an `unnecessary_cast`.

- Source: `zorphy/lib/src/emission/polymorphic_patch_emitter/member_stage.dart`,
  `zorphy/lib/src/helpers/field_cast.dart`
- Tests: `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart`,
  `zorphy/test/helpers/field_cast_test.dart`,
  `zorphy/test/emission/polymorphic_patch_emitter/member_stage_test.dart`

## Cycle 1 → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A nullable field inherited unchanged is written without a cast | `issue_1236_nullable_carrier_unnecessary_cast_test.dart` › `a nullable field inherited unchanged is written without a cast`; `field_cast_test.dart` › `drops the cast when target and carrier are the same nullable type (arrrrny/zorphy#1236)` | DONE |
| 2 | The composed part analyzes clean under `--fatal-infos` (no `unnecessary_cast`) | `issue_1236_nullable_carrier_unnecessary_cast_test.dart` › `the emitted part analyzes clean under --fatal-infos` | DONE |
| 3 | A nullable subtype type drops the cast | `member_stage_test.dart` › `a nullable subtype type drops the cast` | DONE |
| 4 | A non-nullable subtype type keeps the narrowing cast | `member_stage_test.dart` › `a non-nullable subtype type keeps the narrowing cast`; `field_cast_test.dart` › `keeps the narrowing cast for a non-nullable target` | DONE |

## Cycle 2 → tests (the #1237 review finding)

| # | Behavior | Test | Status |
|---:|---|---|---|
| 5 | A nullable target that narrows the carrier type keeps the cast | `field_cast_test.dart` › `keeps the cast when a nullable target narrows the carrier type (arrrrny/zorphy#1236)`; `member_stage_test.dart` › `a nullable subtype type narrowed by the leaf keeps the cast` | DONE |
| 6 | A narrowed nullable leaf keeps its cast and type-checks | `issue_1236_nullable_carrier_unnecessary_cast_test.dart` › `a narrowed nullable leaf keeps its cast and type-checks` | DONE |

## Not in this PR

- The lens setter's pre-existing narrowed-field cast error, observed by the
  cycle-1 probe, is outside this PR's scope. It is tracked as #1239 and fixed
  there (`specs/1239-lens-setter-covariant-nullable-cast/`).

## Verification commands

- `cd zorphy && dart test -j 2 test/helpers/field_cast_test.dart test/emission/polymorphic_patch_emitter/member_stage_test.dart test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart`
  → `00:08 +12: All tests passed!` (cycle 2 green)
- `dart analyze --fatal-infos` on the changed files → `No issues found!`
- Patch slice recorded in the cycle log → `00:06 +189: All tests passed!`
