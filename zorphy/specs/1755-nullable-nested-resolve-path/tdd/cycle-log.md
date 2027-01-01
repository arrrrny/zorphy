# TDD Cycle Log — Issue #1755 (nullable nested resolvePath arms)

The zorphy emitter (4.0.0/5.0.0) omitted JSON-Pointer `resolvePath` arms for
nested nullable object fields, and the contract-test extractor dropped the
matching assertions (5.0.0 masked the bug by going green on an incorrect
part). Fix: treat a nullable nested object as a descent head in both the
emitter (`JsonPointerEmitter._body`) and the extractor
(`ZorphyContractExtractor._pointerPaths`).

---

## Cycle 1 — RED: the regression test fails on the unfixed tree

**Test-first step.** Committed first (83b23959), before any `lib/` edit:

- `zorphy/test/emission/json_pointer_emitter_test.dart` — a new
  `nullable nested object is a descent head with a null-safe arm (#1755)`
  test: a `Decision` with an `Evidence?` field. It asserts the emitted resolver
  delegates `/evidence/...` to `Evidence.resolvePath(remainder)` and executes a
  standalone AOT probe (non-null parent get/set round-trip keeps siblings,
  null parent get→null + set→no-op, null leaf write→no-op, unknown nested
  pointer→null).
- `zorphy/test/contract_test/zorphy_contract_extractor/field_extraction_test.dart` —
  inverted the old "a nullable nested field stays a leaf" test to assert
  `/child/leafId` IS a pointer, and added a chain test asserting the generated
  contract test source contains `resolvePath('/child/leafId')`.

**RED evidence (commands run, unfixed tree):**

- `cd zorphy && dart test -j 2 test/emission/json_pointer_emitter_test.dart`
  → `00:13 +28 -1: Some tests failed.` The new test failed on the exact
  defect: the emitted `Decision.resolvePath` had a flat `evidencePointer`
  arm and no `/evidence/` delegation —
  `Expected: contains 'pointer.startsWith(\'/evidence/\')'` with the actual
  source showing only `evidencePointer => ZorphyLens<Decision, Object?>(...)`.
  (The executable probe would have printed `RESULT_NULL`: `resolvePath`
  returned null for `/evidence/head`.)
- `cd zorphy && dart test -j 2 test/contract_test/zorphy_contract_extractor/field_extraction_test.dart`
  → `00:15 +7 -2: Some tests failed.` The spec's `pointerPaths` were
  `['/id', '/child']` with no `/child/leafId`
  (`Expected: contains '/child/leafId', Actual: ['/id', '/child']`), and the
  emitted contract test source lacked the `resolvePath('/child/leafId')` row.

Two test-harness corrections were needed to reach a clean green (both in the
test file, not the fix): the stub `copyWith` param was emitting `Evidence??`
(double-nullable) for the nullable field, and the probe initially set the
`/evidence/head` leaf to an `Evidence` object instead of a `String`. The RED
itself was clean — it failed on the missing delegation before those mattered.

## Cycle 2 — GREEN: fix lands, every slice green

**Implementation (smallest diff, root cause in both emission sites):**

1. `zorphy/lib/src/emission/json_pointer_emitter.dart` — `_buildResolvePath`
   now collects `nullableNested` (nullable fields whose type names a resolver
   node) alongside `nested`; `_body` emits a null-safe inline lens for each:
   a null parent answers `null`, a write through it (or a null leaf write) is
   a no-op, and the lens path is the head pointer constant joined with the
   child lens's remainder path. Non-nullable nesting keeps the existing
   `ZorphyLens.then` delegation unchanged.
2. `zorphy/lib/src/contract_test/zorphy_contract_extractor/field_extraction.dart`
   — `_pointerPaths` drops the `!field.isNullable` guard so the generated
   contract test asserts the nested nullable pointers (5.0.0's masking bug).

**GREEN evidence (commands run, fixed tree):**

- `cd zorphy && dart test -j 2 test/emission/json_pointer_emitter_test.dart`
  → `All tests passed!` (29 tests, incl. the new executed probe:
  `BEHAVIOR_OK`, `NULLPARENT_OK`, `NULLVALUE_OK`, `UNKNOWN_NULL_OK`).
- `cd zorphy && dart test -j 2 test/contract_test/zorphy_contract_extractor/field_extraction_test.dart`
  → `All tests passed!` (19 tests, incl. the chain test: the generated
  contract test source contains `resolvePath('/child/leafId')`).
- Blast radius (`-j 2`): `test/emission/json_pointer_emitter_test.dart`,
  `json_pointer_emitter_internal_test.dart`, `test/runtime/json_pointer_emitter_test.dart`,
  `test/runtime/lens_evaluated_test.dart` → `All tests passed!` (45).
  `test/contract_test/contract_test_ast_emitter_test.dart`,
  `zorphy_contract_test_builder_test.dart` → `All tests passed!` (63).
- `dart analyze --fatal-warnings` (package-wide) → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on the touched paths → clean
  (reformatted 2 test files, whitespace only).
- `test/release/wire_capability_matrix_test.dart` → `All tests passed!` (16) —
  the behavior-contract matrix: the fix adds nullable-nested descent without
  altering any existing field-kind path.

**Sliced:** ran the two changed files' mirrors + caller/goldens + the wire
capability matrix; full suite deferred to the merge gate (#1184).
## Cycle 3 — RED→GREEN: correction — covariant-narrowed nullable nested arm

**RED (merge task 3b601aaf-1afd-47b4-9570-8995360c31f5, post-#1758 base merge):**
the Cycle-2 nullableNested inline arm emitted
`root.copyWith(<field>: nested.set(<field>, value))` on the base class. For a
covariant-narrowed nullable field (`Animal.pet` narrowed to `Dog?` on `Dog`) the
base `Animal` has no matching `copyWith`, so `test/emission/issue_1239_...` —
"the emitted part analyzes clean under --fatal-infos" — failed with 3 analyzer
infos (`copyWith isn't defined for Animal`, emitted.dart:92). The non-nullable
arm already routed the same field through `_rebuild`'s covariant leaf switch
(the #1239 narrowed cast); the nullable arm bypassed it with a base copyWith.

**GREEN (correction):**

1. `zorphy/lib/src/emission/json_pointer_resolution.dart` — `_JsonPointerResolution._rebuild` gains an optional `cast` flag (default `true`; the non-nullable and flat arms keep their narrowed casts). When `false` it emits the value expression directly, relying on the implicit upcast to the leaf's nullable field type (rule 2: no `unnecessary_cast`).
2. `zorphy/lib/src/emission/json_pointer_emitter.dart` — the nullableNested arm's setter now rebuilds through `_rebuild(..., cast: false)` with the nested write inlined, so covariant-narrowed nullable fields dispatch to the leaf like the non-nullable arm, null-safe on the nullable parent.

**GREEN evidence (fixed tree, merge result b4bab1b6 + correction):**
- `dart test -j 2 test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart` → `All tests passed!` (incl. the clean-under-fatal-infos probe).
- `dart test -j 2 test/emission/json_pointer_emitter_test.dart` → `All tests passed!` (31).
- `dart test -j 2 test/contract_test/zorphy_contract_extractor/field_extraction_test.dart` → `All tests passed!` (19).
- `dart analyze --fatal-infos` on both changed lib files → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on both → clean (0 changed).

**Sliced:** the two changed files' mirrors + the #1239 regression + the contract extractor; full suite deferred to the merge gate (#1184).
