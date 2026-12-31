# TDD Test List — 1501: acceptance follow-up, LOC sub-target on builder_core.dart

Follow-up to PR #1485, closing the #1439 acceptance item #1485 flagged out of
scope: `zorphy/lib/src/shared_part_builder/builder_core.dart` split under the
350 LOC sub-target, inside the 600 LOC `module_size_test.dart` ceiling (#1463).

Backfilled from `tdd/cycle-log.md`. Behaviors credited `DONE` where a named test
asserts them.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `builder_core.dart` sits under the 350 LOC sub-target while the file's behavior is unchanged | `zorphy/test/release/module_size_test.dart` | DONE |
| 2 | The split keeps the builder build path green: shared-part build emits the same output from the sibling parts | `zorphy/test/shared_part_builder/builder_core_build_test.dart` | DONE |
| 3 | The split keeps the graph/topmost-local-roots logic intact (single `_packageGraph`, single `_topmostLocalRoots`) | `zorphy/test/shared_part_builder/builder_core_graph_test.dart` | DONE |
| 4 | Emission output unchanged by the split | `zorphy/test/shared_part_builder/shared_part_builder_emission_test.dart` | DONE |
| 5 | Builder behavior unchanged by the split | `zorphy/test/shared_part_builder/shared_part_builder_test.dart` | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the split cycles and the LOC
measurements before/after.

## Verification commands

- Single test: `dart test -n "<name>" <file>`
- LOC ceiling: `dart test zorphy/test/release/module_size_test.dart` (from the repo root, or the package's own path)