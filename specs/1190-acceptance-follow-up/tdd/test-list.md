# TDD Test List — 1190: acceptance follow-up for PR #1188

Feature: the acceptance items PR #1188 deferred to CI are actually run and
recorded. The RED evidence for rows 1–6 lives in `tdd/cycle-log.md`, taken from
the full `dart test -j 2` run at the merge commit 826cf36c; row 7's two timeouts
were recorded by a later full-suite run (cycle 7). Rows 8–9 are acceptance
checks with no recorded RED, and row 10 (the mutation gate) is pending.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The dependency pin record matches the declared `zuraffa_mutation_gate` constraint | `zorphy/test/release/dependency_constraints_unchanged_test.dart` | DONE |
| 2 | The fast mutation scope carries no process-spawning test | `zorphy/test/release/mutation_scope_guard_test.dart` | DONE |
| 3 | The spawned wire-codec round trip still runs in the proof layer | `zorphy/test/emission/wire_codec_table_runtime_test.dart`, `zorphy/test/emission/wire_codec_table_evaluated_test.dart` | DONE |
| 4 | Every module of the nine monoliths is at most 350 LOC | `zorphy/test/release/module_size_test.dart` | DONE |
| 5 | Every scoped file has a measured mass in `mutation-weights.txt` | `zorphy/test/release/mutation_weights_inventory_test.dart` | DONE |
| 6 | Every `specs/*/` carries a `tdd/test-list.md` | `zorphy/test/release/tdd_backfill_completeness_test.dart` | DONE |
| 7 | The analyzer-heavy suites do not redden on host load | `zorphy/test/api/api_summary_golden_test.dart`, `zorphy/test/emission/issue_1152_object_field_unnecessary_cast_test.dart` | DONE |
| 8 | The full `dart test -j 2` suite passes on this commit | the whole suite — `56:48 +3511 ~1: All tests passed!` | DONE |
| 9 | `dart analyze --fatal-infos` is clean in all three packages | `dart analyze --fatal-infos` in `zorphy`, `zorphy_annotation`, `zorphy/example` | DONE |
| 10 | The `api_summary` surface goldens hold | `tool/api_summary_regenerate.sh --check` in `zorphy` and `zorphy_annotation` | DONE |
| 11 | The mutation gate has a verdict on this commit | `zorphy/mutation-scope.xml` sweep (see the PR body) | PENDING |
