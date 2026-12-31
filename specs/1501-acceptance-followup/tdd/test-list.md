# TDD Test List — 1501: split builder_core.dart under the LOC ceiling

Feature: follow-up to #1485 — bring `zorphy/lib/src/shared_part_builder/builder_core.dart`
(785 LOC) under the 350 LOC target by moving the implementation into cohesive
sibling parts (`builder_core_graph.dart`, `builder_core_build.dart`) while the
class shell stays in `builder_core.dart`. Pure relocation — no behavior change.
The unified `_packageGraph` helper and `_topmostLocalRoots` dedup from #1485 are
preserved across the split.

The split is a relocation, so the coverage is the builder test suite that
exercises the moved surface, unchanged by the split. The full cycle-log and the
verification notes live in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `builder_core.dart` stays under the LOC ceiling (class shell + `_CachedIr` only) | `zorphy/test/shared_part_builder/builder_core_test.dart` | DONE |
| 2 | Package-graph helpers (`_PkgGraph`, `_isGeneratedPart`, `_resolveLibrary`, `_hierarchyComponent`) behave after the move to `builder_core_graph.dart` | `zorphy/test/shared_part_builder/builder_core_graph_test.dart` | DONE |
| 3 | Build orchestration (`_build`, `_validatePartDirective`) and IR-cache methods behave after the move to `builder_core_build.dart` | `zorphy/test/shared_part_builder/builder_core_build_test.dart` | DONE |
| 4 | Support helpers (`_packageRoot`, `_enumerateLibGraph`, `_withLibrary`, `_buildEdges`, `_samePackageClosure`, `_topmostLocalRoots`) behave after the move | `zorphy/test/shared_part_builder/builder_core_support_test.dart` | DONE |
| 5 | Shared-part cache behavior is unchanged by the relocation | `zorphy/test/parser/shared_part_builder_cache_test.dart` | DONE |
| 6 | The module-size ceiling test still passes with the split layout | `zorphy/test/module_size_test.dart` | DONE |

## Not covered by a test, and why

- Pure relocation with no behavior change, so no new behavior row is owed — the
  rows above are the relocated surface under its existing tests, not new
  coverage.
