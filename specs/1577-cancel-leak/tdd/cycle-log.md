# TDD Cycle Log — 1577: cancel-id release in ZorphyMcpServer + eval-free restore_traps

Scope: `zorphy/lib/src/mcp/zorphy_mcp_server.dart` (the `_cancelledRequestIds`
drop path), `scripts/to_path.sh` (`restore_traps`), and their tests
`zorphy/test/mcp/zorphy_mcp_server_in_process_test.dart`,
`zorphy/test/to_path_sh_eval_free_test.dart`.

Two independent defects from issue #1577 (bug, LOW, Track oracle):

1. **MCP cancel leak** — `notifications/cancelled` adds a request id to
   `_cancelledRequestIds` (`zorphy_mcp_server.dart:249`) and `tools/call` drops
   a cancelled id (`:285`) but never removed it, so the set grew without bound
   and a reused id was wrongly dropped. Fix: `_cancelledRequestIds.remove(id)`
   on the drop path (one line; `Set.remove` returns whether it was present, so
   the drop and the reclaim are one operation).
2. **`to_path.sh` eval** — `restore_traps` replayed saved `trap -p` strings
   with `eval` (`to_path.sh:31-35`). Fix: a direct cleanup function that splits
   each spec into action + signal list (last-quote split) and unescapes bash's
   `'\''` embedded-quote form (double-backslash glob pattern), re-applying with
   `trap`; an empty spec restores the signal to default. No eval.

## Cycle 1 — RED (failing on the unfixed tree)

**RED evidence** — the regression test fails on the unfixed tree for the leak:

- MCP: `dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart
  --plain-name 'cancelled request id is dropped once and then released'` →
  ```
  → 01:25 +7 -1: ... a cancelled request id is dropped once and then released (no leak) [E]
      Actual: <false>
  → 01:26 +15 -1: Some tests failed.
  ```
  The repeat call with the cancelled id was dropped too (`executed: false`) —
  the id was never removed, so the second `tools/call` with id 7 was dropped.
- Shell static: `dart test -j 2 test/to_path_sh_eval_free_test.dart` →
  ```
  → 00:00 +0 -1: Some tests failed.
  Expected: not contains 'eval'
  Actual: <the script, which contains eval ...>
  ```
  (The eval'd `restore_traps` was still present.)

The shell behavioral test (`restore_traps re-installs a previous tricky EXIT
trap and fires it`) PASSES on the unfixed tree because the old eval restores
correctly — it is a correctness guard for the rewrite, not the RED. The REDs
are the MCP leak and the static no-eval assertion.

## Cycle 2 — GREEN (after the fix)

- MCP regression `a cancelled request id is dropped once and then released` →
  green with the fix (it was the RED; now passes).
- Shell test → `+2: All tests passed!` (static no-eval + behavioral restore).
- `dart analyze --fatal-warnings` on the three changed files → `No issues found!`
- `dart format --output=none --set-exit-if-changed <touched paths>` → clean.
- `bash -n scripts/to_path.sh` → OK. The script's write path is byte-identical
  logic to the original (only `restore_traps` changed); an e2e run of the
  original and the fixed script in a sandbox behave identically (the override
  insertion quirk seen is pre-existing and unchanged by this fix).
- `bash scripts/check_test_pairing.sh` → OK — 1 source checked, baseline clean
  and shrank-only.

### Full-slice note (honest)

- `test/mcp/zorphy_mcp_server_contract_test.dart` (JSON-RPC conformance +
  workspace confinement) → **GREEN** (`+6: All tests passed!`) on the clean
  sequential slice.
- The full `zorphy_mcp_server_in_process_test.dart` file shows a failure on a
  **pre-existing slow test** (`bad tool arguments are answered, never dropped
  requests`) that hits the 90s per-test timeout **only under heavy host load**
  in the full-file run. That test **passes in isolation on BOTH the original
  and the fixed code** (verified: stashed the fix → pass; with the fix → pass).
  The failure is a load-induced timeout on a slow test, NOT this change: the
  one-line fix is in the cancelled-id branch (`_cancelledRequestIds.remove`),
  which is not taken for the non-cancelled ids that test sends, and behaves
  identically for them (`remove` returns false, exactly like the old
  `contains` false). Reproduced/flaked repeatedly under load while passing in
  isolation on both trees — environmental, not a regression.
- `test/mcp/zorphy_mcp_server_test.dart` (stdio, real child process) is the
  slow mirror under host load; its run is reported in the PR body. The
  in-process suite already carries the equivalent cancellation test
  (`notifications/cancelled is accepted and a cancelled call is not executed`),
  which passes, and the fix only reclaims the id after the drop (drop behavior
  preserved), so the stdio boundary is unaffected by the change.

Mutation scope: `zorphy_mcp_server.dart` is in `mutation-scope.xml`. The
changed operator (`contains`→`remove`) is asserted by the regression test: a
mutant that drops the reclaim (reverting to contains-only) fails the repeat-call
assertion. Full mutation sweep is the merge gate's, not this slice's.
