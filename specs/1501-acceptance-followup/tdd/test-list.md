# TDD Test List — 1501: split builder_core.dart under the LOC ceiling

Feature: `zorphy/lib/src/shared_part_builder/builder_core.dart` is split into
sibling files (the three static methods became top-level functions in their
own modules) so every hand-written lib module is ≤600 LOC, and the moved
build/cache/graph paths keep their paired tests. RED evidence for each cycle
lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy/test/shared_part_builder/builder_core_graph_test.dart`
and `zorphy/test/shared_part_builder/builder_core_build_test.dart` (the new
paired tests), guarded by `zorphy/test/release/module_size_test.dart`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | The moved build/cache/graph paths still work after the split (the new paired tests) | `builder_core_graph_test.dart` and `builder_core_build_test.dart` — the 5 new paired tests (build/cache/graph behavior preserved) | COMPLETE |
| 2 | The LOC ceiling gate still passes: every hand-written lib module is ≤600 LOC | `module_size_test.dart` — every hand-written lib module is <= 600 LOC (full scan) | COMPLETE |
| 3 | The pre-existing shared-part suites still green (57 passed: build/cache/graph behavior preserved) | `test/shared_part_builder/` + `shared_part_builder_test.dart` + `shared_part_builder_emission_test.dart` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of the new sibling modules.** The split is
  behavior-preserving; the files are graded by the merge gate, and this PR
  pins the LOC ceiling plus the moved-path tests, not their scope.