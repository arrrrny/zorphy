# TDD Test List — 1501: acceptance follow-up — split `builder_core.dart` under the LOC ceiling

Follow-up to PR #1485, closing the acceptance item from #1439 that #1485
flagged out of scope: bring `zorphy/lib/src/shared_part_builder/builder_core.dart`
well under the 350 LOC target via a sibling-file split (the module ceiling is
the 600 LOC `module_size_test.dart` ceiling from #1463). Behavior-preserving.

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `builder_core.dart` and its siblings are under the LOC/module ceiling | `zorphy/test/release/module_size_test.dart` | DONE |
| 2 | The split is behavior-preserving: build/graph/emission still pass | `zorphy/test/shared_part_builder/builder_core_build_test.dart`, `zorphy/test/shared_part_builder/builder_core_graph_test.dart`, `zorphy/test/shared_part_builder_emission_test.dart`, `zorphy/test/shared_part_builder_test.dart` | DONE |

## Not covered by a test, and why

- None — the LOC ceiling and the post-split behavior are asserted by the named suites.