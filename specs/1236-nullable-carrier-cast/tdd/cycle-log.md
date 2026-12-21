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
