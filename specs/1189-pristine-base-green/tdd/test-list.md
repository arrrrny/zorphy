# TDD Test List — 1189: pristine base green

Feature: restore `master` to green so the pool's blocked merge tasks can be
requeued (forklift issue #997). Every failure below was pre-existing on
`origin/master` and is repaired surgically, with no behavior change.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Every module of the nine monoliths stays at or under the 350 LOC ceiling | `zorphy/test/release/module_size_test.dart` | COMPLETE |
| 2 | Every scoped mutation source has a measured row in the committed partition table | `zorphy/test/release/mutation_weights_inventory_test.dart` | COMPLETE |
| 3 | The fast mutation scope (`test/runtime/`) carries zero process-spawning files | `zorphy/test/release/mutation_scope_guard_test.dart` | COMPLETE |
| 4 | Every `specs/*/` carries a `tdd/test-list.md` | `zorphy/test/release/tdd_backfill_completeness_test.dart` | COMPLETE |
| 5 | The recorded dependency constraint pins match the packages' pubspecs | `zorphy/test/release/dependency_constraints_unchanged_test.dart` | COMPLETE |

## Base repair 2 (2026-12-20) — rows 1 and 4 recurred, plus four more

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 6 | The MCP part split stays under the 350 LOC ceiling (`entity_tools.dart` 276, `tool_dispatch.dart` 209) | `zorphy/test/release/module_size_test.dart` | COMPLETE |
| 7 | No bare `catch` clause in any package's `lib/` (the CLI boundary names `Object`) | `zorphy/test/audit/no_bare_catch_audit_test.dart` | COMPLETE |
| 8 | `-0.0` folds onto `0.0` in the canonical intent JSON (#1197's contract) | `zorphy/test/runtime/intent_digest_evaluated_test.dart` | COMPLETE |
| 9 | A missing required MCP tool argument is a `-32602` protocol error naming the argument | `zorphy/test/cli/mcp_tools_test.dart` | COMPLETE |
| 10 | The committed `api.txt` matches the API the tree generates | `zorphy/test/api/api_summary_golden_test.dart` | COMPLETE |
