# TDD Test List — 1236: the nullable `copyWith` carrier emits no cast

Feature: the shared patch's `apply` wrote every field through
`PatchValue.valueOrNull` into `copyWith`, casting to the subtype's declared
type. For a nullable declared type the cast cannot narrow (the `copyWith`
parameter is the `Object?` sentinel), so `dart analyze --fatal-infos` rejected
the generated part with `unnecessary_cast`. `copyWithCarrierCast` now drops the
cast only when the target is nullable AND equal to the carrier type, and keeps
the narrowing cast for a covariant-narrowed leaf.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | An unchanged inherited nullable field emits `valueOrNull` with no cast, and the composed part analyzes clean under `--fatal-infos` | `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart` | DONE |
| 2 | A covariant-narrowed nullable leaf field (`$Animal? pet` → `$Dog? pet`) still emits `as Dog?` | `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart` | DONE |
| 3 | `copyWithCarrierCast` unit behavior: no cast when target is nullable and equals the carrier; narrowing cast otherwise | `zorphy/test/helpers/field_cast_test.dart` | DONE |
| 4 | The mirrored pair asserts the emitted apply arm for both shapes | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_test.dart` | DONE |
| 5 | The patch golden and runtime slices stay green after the carrier change | `zorphy/test/golden/polymorphic_patch_golden_test.dart`, `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart`, `zorphy/test/runtime/intermediate_patch_test.dart`, `zorphy/test/runtime/polymorphic_patch_test.dart`, `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | DONE |

## Not covered by a test, and why

- The pre-existing narrowed-field cast error in the lens setter was outside
  this change's scope; it is the defect `specs/1239-…` carries.
