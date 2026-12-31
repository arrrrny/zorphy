# Cycle Log — 1586: deduplicate conflictingPaths, sort comparator, className/snakeName, and _dartKeywords

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-30. Issue: arrrrny/zorphy#1586.

---

This chore is a pure, behavior-preserving deduplication: four duplicated or
scattered helpers collapse into one shared, canonical implementation each, with
no observable behavior change (verified by mechanical diff of the removed
copies against the kept ones). Because there is no behavioral RED by
construction — the duplicates were byte-identical — the RED evidence below is
the shape-2 required by `scripts/tdd_artifact_gate.sh` (a
behavior-preserving mutation sweep under the unchanged-test lock): for each
consolidated helper, a genuine behavioral mutant is injected into the consolidated
code, the paired test that pins it is shown to FAIL (RED), and the mutant is
reverted to the correct consolidated helper (GREEN). That proves the paired suite
kills mutants in the consolidated code — the deduplication did not strand any
behavior untested.

## Cycle 1 — `_compareSortValues` is one shared helper (ZorphySort + ZorphyKeySort)

**Behavior.** `ZorphySort.compare` and `ZorphyKeySort.compare` each carried a
private copy of the value comparator (null placement, bool order, enum order,
Comparable natural order, unorderable→0, descending). They now both delegate to
one `_compareSortValues(a, b, {nullsFirst, descending})`. Rules unchanged:
nulls land where `nullsFirst` says and are NOT flipped by `descending`
(issue #845); value comparisons are; unorderable→0; two nulls→0.

**RED evidence (command run, output excerpted).** Injected a null-placement
mutant into the consolidated helper (nulls forced last, ignoring `nullsFirst`)
and ran the paired sort tests:

- `cd zorphy_annotation && dart test -j 2 test/zorphy_predicates_combinators_test.dart test/zorphy_key_sort_test.dart`
  → `00:00 +9 -2: Some tests failed.`
  - `test/zorphy_predicates_combinators_test.dart: combinators part: ZorphySort.compare nulls and bool/mixed edges [E]`
    `Expected: <-1>` / `Actual: <1>`
  - `test/zorphy_key_sort_test.dart: ZorphyKeySort a null sorts last by default and first with nullsFirst [E]`
    `Expected: <-1>` / `Actual: <1>`

**GREEN step.** Reverted the mutant to the correct consolidated helper (null
placement honors `nullsFirst`; `descending` flips only the value result).

**GREEN evidence (same command):**

- `cd zorphy_annotation && dart test -j 2 test/zorphy_predicates_combinators_test.dart test/zorphy_key_sort_test.dart`
  → `00:00 +22: All tests passed!`

## Cycle 2 — className/snakeName delegate to the shared `NamingUtils`

**Behavior.** `EntityConfig.className`/`.snakeName` and `EnumConfig.className`/
`.snakeName` each carried a private PascalCase/snake_case implementation. They
now delegate to `NamingUtils.toPascalCase` / `NamingUtils.toSnakeCase`
(`zorphy/lib/src/utils/naming_utils.dart`), whose logic is byte-identical to the
removed copies. (`UnionVariantDefinition.className` was left original — its
leading-`$$` strip is a distinct implementation, not a duplicate.)

**RED evidence (command run, output excerpted).** Injected a separator mutant
into the shared `NamingUtils.toSnakeCase` (dropped the interior underscore) and
ran the paired naming/entity-config tests:

- `cd zorphy && dart test -j 2 test/utils/naming_utils_test.dart test/cli/models/entity_config_test.dart`
  → `00:00 +15 -1: Some tests failed.`
  - `test/utils/naming_utils_test.dart: NamingUtils.toSnakeCase lowercases the leading char and underscores interior caps [E]`
    `Expected: 'user_name'` / `Actual: 'username'`

**GREEN step.** Reverted the mutant to the correct shared helper.

**GREEN evidence (same command):**

- `cd zorphy && dart test -j 2 test/utils/naming_utils_test.dart test/cli/models/entity_config_test.dart`
  → `00:00 +46: All tests passed!`

## Cycle 3 — `_dartKeywords` is one shared set in `engine.dart`

**Behavior.** `zorphy/lib/src/json_to_entity/engine.dart` carried a local
`_dartKeywords` const; the field-name escalator (`dartFieldName`) now uses the
shared `@internal const Set<String> dartKeywords` (canonical home, non-exported
so it does not churn `api.txt` and does not trip `invalid_export_of_internal_element`).
Behavior identical: a keyword field gets a trailing `_`.

**RED evidence (command run, output excerpted).** Removed `'class'` from the
consolidated set and ran the engine/field-helpers tests:

- `cd zorphy && dart test -j 2 test/json_to_entity/engine_test.dart test/cli/entity_creator/field_helpers_test.dart`
  → `00:00 +1 -1: Some tests failed.`
  - `test/json_to_entity/engine_test.dart: dartFieldName keyword-escapes with a trailing underscore [E]`
    `Expected: 'class_'` / `Actual: 'class'`

**GREEN step.** Restored `'class'` to the consolidated set.

**GREEN evidence (same command):**

- `cd zorphy && dart test -j 2 test/json_to_entity/engine_test.dart test/cli/entity_creator/field_helpers_test.dart`
  → `00:15 +28: All tests passed!`

## Cycle 4 — `conflictingPaths` is one canonical implementation (the `ZorphyPatchAlgebra` extension)

**Behavior.** `PatchBase` carried a concrete `conflictingPaths` method while the
`ZorphyPatchAlgebra` extension in `patch.dart` also implemented it — two copies
that could drift. The `PatchBase` overload was removed; the public extension is
the single canonical implementation (it delegates the JSON-pointer boundary to
`zorphyConflictPath`). Behavior identical (whole-value replacement conflicts with
an element edit beneath it; disjoint paths do not — #1001).

**RED evidence (command run, output excerpted).** Injected an over-report mutant
into the consolidated extension (treats every pair as conflicting) and ran the
patch tests:

- `cd zorphy && dart test -j 2 test/emission/patch_three_way_merge_test.dart`
  → `00:00 +4 -2: Some tests failed.`
  - `conflictingPaths disjoint scalar edits do not conflict [E]`
    `Expected: empty` / `Actual: Set:['/title']`
  - `conflictingPaths a list edit and a disjoint map edit do not conflict [E]`
    `Expected: empty` / `Actual: Set:['/tags']`

**GREEN step.** Reverted the mutant to the correct extension (delegates to
`zorphyConflictPath`, which returns the boundary path or null).

**GREEN evidence (same command, and the paired base test):**

- `cd zorphy && dart test -j 2 test/emission/patch_three_way_merge_test.dart`
  → `00:00 +17: All tests passed!`
- `cd zorphy_annotation && dart test -j 2 test/patch_base_test.dart`
  → `00:00 +17: All tests passed!`

---

## Slice runs (full suite deferred to the merge gate)

- `zorphy_annotation`: `zorphy_predicates_combinators_test`, `zorphy_key_sort_test`,
  `zorphy_query_predicates_test`, `patch_base_test` → green (slice 1, +68).
- `zorphy` `test/cli/models/entity_config_test`, `test/runtime/entity_config_test`,
  `test/json_to_entity/engine_test`, `test/json_to_entity/from_json_pipeline_test`
  → green (slice 3, +101).
- `zorphy` `test/cli/entity_creator_test`, `test/cli/entity_creator/field_helpers_test`,
  `test/utils/naming_utils_test` → green (slice 4, +68).
- `zorphy` conflictingPaths callers (`patch_algebra_evaluated_test`,
  `patch_base_evaluated_test`, `patch_three_way_merge_test`,
  `entity_descriptor_evaluated_test`) → green (slice 2, +71).

Pre-existing reds unrelated to this change (not fixed, noted per the brief's
escape hatch): 96 `example/` + `test/audit/` analyze errors from not running
codegen (no generated `.zorphy.dart` in a fresh clone), and one info at
`zorphy/lib/src/parser/hierarchy_resolver.dart:344`
(`unnecessary_string_interpolations`).