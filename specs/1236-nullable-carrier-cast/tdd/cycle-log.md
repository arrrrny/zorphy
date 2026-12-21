# TDD Cycle Log — Issue #1236 (nullable copyWith carrier emits `as T?`)

Append-only evidence for the
`zorphy/lib/src/emission/polymorphic_patch_emitter/member_stage.dart` +
`zorphy/lib/src/helpers/field_cast.dart` change carried by `fix/issue-1236`.
Companion tests: `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart`
(the end-to-end `--fatal-infos` probe), the mirrored pair
`zorphy/test/emission/polymorphic_patch_emitter/member_stage_test.dart`, and the
extended `zorphy/test/helpers/field_cast_test.dart`.

The defect: the shared patch's `apply` writes every field through
`PatchValue.valueOrNull` (already `V?`) into the target's `copyWith`, casting to
the subtype's declared type. For a NULLABLE declared type the cast cannot
narrow, and since a nullable field's `copyWith` parameter is the `Object?`
sentinel, the cast is never needed at all: `dart analyze --fatal-infos` rejects
the generated part with `unnecessary_cast` (21 warnings on
`url_template.zorphy.dart` in arrrrny/dart_web_scraper: 7 subtypes × 3 nullable
fields).

---

## Cycle 1 — RED: the analyze probe fails against the pre-fix carrier

**Test-first step.** The `$UrlTemplate` fixture (a polymorphic root whose
`metadata`/`createdAt` nullable fields every subtype inherits unchanged, plus a
non-nullable `id`) was composed through the production `ArchetypeComposer`
before the carrier was corrected; the probe analyzes the part under
`--fatal-infos`.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart`
  → `00:08 +0 -2: Some tests failed.`; the analyzer output:
  - `warning - emitted.dart:914:15 - Unnecessary cast. Try removing the cast. - unnecessary_cast`
  - `warning - emitted.dart:917:15 - Unnecessary cast. Try removing the cast. - unnecessary_cast`
  - `warning - emitted.dart:925:15 - Unnecessary cast. Try removing the cast. - unnecessary_cast`
  - `warning - emitted.dart:928:15 - Unnecessary cast. Try removing the cast. - unnecessary_cast`
  - `4 issues found.`
  - the generated carrier lines: `: this.createdAt.valueOrNull as DateTime?,`

**GREEN step.** `_applyArgument` now casts through `copyWithCarrierCast`, which
returns the expression unchanged when the target type is nullable (the
`copyWith` parameter accepts `Object?`) and keeps the narrowing cast otherwise.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/helpers/field_cast_test.dart test/emission/polymorphic_patch_emitter/member_stage_test.dart test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart`
  → `00:08 +9: All tests passed!`
- the same probe → `dart analyze --fatal-infos lib/emitted.dart` → `No issues found!`
- `cd zorphy && dart test -j 2 test/golden/polymorphic_patch_golden_test.dart test/runtime/polymorphic_patch_emitter_evaluated_test.dart test/runtime/intermediate_patch_test.dart test/runtime/polymorphic_patch_test.dart test/emission/polymorphic_patch_emitter_test.dart`
  → `00:06 +189: All tests passed!`

## Cycle 2 — RED: a narrowed nullable field still needs its cast (#1237 review)

**Finding.** Both reviewer bots flagged the same defect in cycle 1's helper:
`copyWithCarrierCast` dropped the cast for EVERY nullable target, but
`_applyArgument` passes the LEAF's declared type. When a leaf covariant-narrows
an inherited nullable field (`$Animal? pet` -> `$Dog? pet`) the carrier stays
`PatchValue<Animal?>`, so `valueOrNull` is `Animal?` while the public
`DogCopyWith.call` takes `Dog?`; dropping the cast emits
`argument_type_not_assignable` (`Animal?` can't be assigned to `Dog?`).

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/helpers/field_cast_test.dart test/emission/polymorphic_patch_emitter/member_stage_test.dart`
  → `Some tests failed.`
  - `test/helpers/field_cast_test.dart:68:28: Error: Too few positional arguments: 2 required, 1 given.` (the new carrier/target signature does not exist yet)
  - member_stage: `Expected: contains 'pet: this.pet.isUnchanged ? target.pet : this.pet.valueOrNull as Dog?,'` / `Actual: … pet: this.pet.isUnchanged ? target.pet : this.pet.valueOrNull, …`
- The end-to-end probe, with the carrier fix stashed back to the base commit:
  `cd zorphy && dart test -j 2 test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart --name 'narrowed nullable leaf'`
  → `+0 -1: Some tests failed.` at the token assertion.

**GREEN step.** `copyWithCarrierCast` now takes the carrier's own type and the
target type: it drops the cast only when the target is nullable AND equal to
the carrier type, and otherwise keeps `narrowingCast`. `_applyArgument` passes
`carrierType: _concreteType(field.type)` and `targetType: narrowedType`.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/helpers/field_cast_test.dart test/emission/polymorphic_patch_emitter/member_stage_test.dart test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart`
  → `00:08 +12: All tests passed!`
- the composed narrowed probe: the apply arm emits
  `this.pet.valueOrNull as Dog?` and the analyzer reports no issue on its line
  under `--fatal-infos` (the lens setter's pre-existing narrowed-field cast
  error is outside this PR's scope).
- `cd zorphy && dart test -j 2 test/golden/polymorphic_patch_golden_test.dart test/runtime/polymorphic_patch_emitter_evaluated_test.dart test/runtime/intermediate_patch_test.dart test/runtime/polymorphic_patch_test.dart test/emission/polymorphic_patch_emitter_test.dart`
  → `00:06 +189: All tests passed!`
- `dart analyze --fatal-infos` on the five changed files → `No issues found!`
