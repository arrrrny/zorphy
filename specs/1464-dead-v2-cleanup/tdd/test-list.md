---
feature: 1464-dead-v2-cleanup
loop: outside-in
spec_criteria: 3
suite_baseline: green
---
# Test List — 1464: remove dead v2 codegen helpers and the analyzer-13 detector

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | dead v2 string-concatenation patch helpers and the analyzer-13 detector are deleted with their orphaned coverage | #1464 | unit | DONE | `zorphy/test/runtime/helpers_evaluated_test.dart` |
| R2 | the live helper and MCP contract surface still passes after removal | #1464 | unit | DONE | `zorphy/test/runtime/helpers_evaluated_test.dart`, `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` |
| R3 | mutation manifests, pairing baseline and the lib/src deletion changelog reflect the removed paths | #1464 | unit | DONE | `zorphy/test/mutation_scope_inventory_test.dart`, `zorphy/test/release/lib_src_tree_diff_guard_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the shared-resources busy-wait singleton is gone from the MCP entrypoint and contract suite | #1464 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` |
| N2 | the helper evaluation suite keeps the 4 live helper groups and drops the dead ones | #1464 | unit | DONE | `zorphy/test/runtime/helpers_evaluated_test.dart` |
