---
feature: 1577-cancel-leak
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1577: cancel-id release in ZorphyMcpServer + eval-free restore_traps

Backfilled against the landed fix. The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a `notifications/cancelled` id that a later `tools/call` reuses is DROPPED on the first call and ACCEPTED on the second (the set no longer grows without bound and a reused id is not wrongly dropped forever) | #1577 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server_in_process_test.dart` |
| R2 | `restore_traps` in `scripts/to_path.sh` re-applies saved traps with NO `eval`: each saved spec is split into action + signals and re-applied with `trap`, an empty spec restores the default | #1577 | unit | DONE | `zorphy/test/to_path_sh_eval_free_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `Set.remove` on the drop path is the reclaim: the dropped id leaves `_cancelledRequestIds` | #1577 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server_in_process_test.dart` |
| N2 | the eval-free path handles bash's `'\''` embedded-quote form and multi-signal specs (`INT TERM`) | #1577 | unit | DONE | `zorphy/test/to_path_sh_eval_free_test.dart` |
