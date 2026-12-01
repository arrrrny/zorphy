# TDD Cycle Log — Issue #433 (dynamic patch value decoder keeps a legal null)

Append-only evidence for the `zorphy/lib/src/emission/polymorphic_patch_emitter.dart`
change carried by `fix/issue-433`. Companion to the evaluated suite
`zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` and the
runtime suite `zorphy/test/runtime/polymorphic_patch_wire_test.dart`.

The defect: the patch-boundary decoder for a `Map<String, dynamic>?` field
(e.g. `argSchema`) emitted its map **value** decoder as
`ZorphyPatchWire.as<dynamic>(entry, entryPath, violations)` **without
`nullable: true`**, and a top-level `dynamic` field never emitted the
explicit-null CLEAR branch. A legal `null` inside the map — `{'const': null}`,
valid JSON-schema — recorded a violation and was dropped; an explicit null on a
top-level `dynamic` field fell through to the unchanged sentinel, losing the
clear. Both rejected valid `argSchema` payloads at the boundary (surfaced in
zuraffa PR #2231).

---

## Cycle 1 — RED: evaluated suite fails against the pre-fix emitter

**Test-first step.** The evaluated assertions and the runtime wire cases were
added before `polymorphic_patch_emitter.dart` was corrected. The evaluated
suite pins the exact emitted fragment (`nullable: true` on the dynamic map
value reader; the explicit-null CLEAR branch for a top-level `dynamic` field);
the runtime suite proves the decoded behavior.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/runtime/polymorphic_patch_emitter_evaluated_test.dart`
  → `00:02 +52 -2: Some tests failed` against the pre-fix emitter
  (merge-base `ea422e1`); excerpt:
  - `fromWire (concrete) Map<String, dynamic> value decoder passes nullable:
    true (#433)` — `Expected: true` / `Actual: <false>` (the emitter omitted
    `nullable: true`).
  - `fromWire (concrete) top-level dynamic field gets the explicit-null CLEAR
    branch (#433)` — `Expected: true` / `Actual: <false>` (the `nullBranch`
    guard was `nullable` only, so a top-level `dynamic` field emitted no
    `if (value == null) return …set(null)` branch).

**GREEN step.** Corrected `PolymorphicPatchEmitter`: the value reader now
passes `nullable: true` for a `dynamic` type
(`ZorphyPatchWire.as<dynamic>(..., nullable: true)`), and the `nullBranch`
guard emits the explicit-null CLEAR branch for a top-level `dynamic` field
(`(nullable || declared == 'dynamic')`), so an explicit null is a deliberate
set-to-null rather than a dropped clear.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/runtime/polymorphic_patch_emitter_evaluated_test.dart`
  → `All tests passed!` (the `-2` failures gone).
- `cd zorphy && dart test -j 2 test/runtime/polymorphic_patch_wire_test.dart`
  → `00:00 +23: All tests passed!` — the `Map<String, dynamic>` legal-null
  runtime cases (`a null map value decodes cleanly and is retained`,
  `non-null argSchema maps still decode unchanged`) green.

## Cycle 2 — no-regression sweep

- `cd zorphy && dart test -j 2 test/runtime/` — full runtime suite green.
- `dart analyze` / `dart format` clean on the touched files.