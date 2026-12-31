# TDD Test List — 1586: deduplicate conflictingPaths, sort comparator, className/snakeName, _dartKeywords

Feature: four duplicated or scattered helpers collapse into one shared,
canonical implementation each, with no observable behavior change (verified by
mechanical diff of the removed copies against the kept ones). The RED evidence
for every cycle is the shape-2 mutation sweep recorded in
`tdd/cycle-log.md` — a genuine behavioral mutant injected into the consolidated
code, its paired test shown failing (RED), then reverted to the correct
implementation (GREEN).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `ZorphySort.compare` and `ZorphyKeySort.compare` delegate to one shared `_compareSortValues(a, b, {nullsFirst, descending})`; null placement honors `nullsFirst` and is not flipped by `descending`, value comparisons are, unorderable→0, two nulls→0 | `zorphy_annotation/test/zorphy_predicates_combinators_test.dart`, `zorphy_annotation/test/zorphy_key_sort_test.dart` | COMPLETE |
| 2 | `EntityConfig.className`/`.snakeName` and `EnumConfig.className`/`.snakeName` delegate to the shared `NamingUtils.toPascalCase` / `NamingUtils.toSnakeCase` (byte-identical logic); `UnionVariantDefinition.className` keeps its distinct leading-`$$` strip | `zorphy/test/utils/naming_utils_test.dart`, `zorphy/test/cli/models/entity_config_test.dart` | COMPLETE |
| 3 | `zorphy/lib/src/json_to_entity/engine.dart` uses one shared `@internal const Set<String> dartKeywords`; a keyword field still gets a trailing `_` (e.g. `class` → `class_`) | `zorphy/test/json_to_entity/engine_test.dart`, `zorphy/test/cli/entity_creator/field_helpers_test.dart` | COMPLETE |
| 4 | The `ZorphyPatchAlgebra` extension is the single canonical `conflictingPaths` (delegating the JSON-pointer boundary to `zorphyConflictPath`); the `PatchBase` concrete overload was removed; whole-value replacement conflicts with an element edit beneath it, disjoint paths do not | `zorphy/test/emission/patch_three_way_merge_test.dart`, `zorphy_annotation/test/patch_base_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory: the mutants were injected and their
paired suites shown failing before each revert to the consolidated helper.

## Not in this PR (named, not silently dropped)

- **Full-suite / mutation sweep of the consolidated files.** The merge gate
  grades the suites; the cycle-log records the shape-2 sweeps per helper.

## Pre-existing reds noted (not fixed, per the brief's escape hatch)

- 96 `example/` + `test/audit/` analyze errors from not running codegen in a
  fresh clone (no generated `.zorphy.dart`).
- One info at `zorphy/lib/src/parser/hierarchy_resolver.dart:344`
  (`unnecessary_string_interpolations`).