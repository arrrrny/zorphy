# TDD Test List — 1026: decompose the nine monoliths and clear the mutation backlog

Feature: the nine `zorphy` sources over 1,000 LOC are split along their AST-stage
boundaries into modules of at most 350 LOC, the mutation backlog (11 `zorphy`
files + the 3 reverted `zorphy_migrator` files) is driven to zero survivors, the
8 unprobed exclusions are measured, and the three packages release in lockstep.

The RED evidence for every row lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file / command | Status |
|---:|---|---|---|
| 1 | Every module of the nine monoliths is at most 350 lines | `zorphy/test/release/module_size_test.dart` | DONE |
| 2 | No `lib/src` source was deleted by the split (parts, not removals) | `scripts/check_lib_src_tree.sh` | DONE |
| 3 | Class and file naming stays consistent across the split | `scripts/check_class_names.sh` | DONE |
| 4 | The mutation scope and weights describe every hand-written source | `zorphy/test/release/mutation_scope_inventory_test.dart`, `zorphy/test/release/mutation_weights_inventory_test.dart` | DONE |
| 5 | `zorphy_migrator/lib/src/cli.dart` has zero survivors | `zorphy_migrator/test/migration_test.dart` (CLI group, 25 tests) under the mutation sweep | IN PROGRESS |
| 6 | `zorphy_migrator/lib/src/exchangeable_detector.dart` has zero survivors | `zorphy_migrator/test/exchangeable_detector_test.dart` under the mutation sweep | TODO |
| 7 | `zorphy_migrator/lib/src/rewriter.dart` has zero survivors | `zorphy_migrator/test/rewriter_test.dart` under the mutation sweep | TODO |
| 8 | The 11 `zorphy` backlog files have zero survivors | one-file sweeps of the ladder (`scripts/mutation_test_command.sh`) | IN PROGRESS (1/11 promoted: `json_to_entity.dart`) |
| 9 | Every declared exclusion is measured (no `unprobed` rows) | `scripts/probe_exclusion.sh <path>` per row | TODO |
| 10 | `mutationBacklogBudget` and `mutationUnprobedBudget` are 0 | `zorphy/test/release/mutation_scope_inventory_test.dart` | TODO |
| 11 | The three packages are version-synced | `scripts/check_version_sync.sh` | DONE (3.8.3) |
| 12 | A fresh consumer resolves and compiles against the candidate annotation | `scripts/check_lockstep_consumer.sh` | DONE |
| 13 | The candidate annotation compiles the published downstream | `scripts/check_downstream_compat.sh` | DONE |
| 14 | The release gate passes on a clean checkout | `scripts/publish.sh 3.8.3 --dry-run` on the release lane | TODO |

## Not covered by a test, and why

- The live `pub.dev` upload is a release-lane action (`scripts/publish.sh`), not
  something an implement task can prove; the dry run and the version-sync check
  are the gate this branch can run.
- `zorphy_migrator/test/smoke_e2e_test.dart` cannot run on this host: its
  fixture shells out to `dart pub get`, and pub.dev answers `Saved credential …
  requires environment variable named "DART_PUB_TOKEN" but not defined`. The
  sweep judge therefore names the migrator suites explicitly, without it.
