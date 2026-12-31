---
feature: 1563-deep-equality-patch-ops
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1563: deep equality/hash on element-level patch ops

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | the six element-level ops (`ListAppend`, `ListUpdateAt`, `ListUpsert`, `MapPut`, `SetAdd`, `SetRemove`) compare and hash their carried collection values with deep equality; `SetReplaceAll` stays on its #1462 design | #1563 | unit | DONE | `zorphy_annotation/test/list_patch_op_test.dart`, `zorphy_annotation/test/map_patch_op_test.dart`, `zorphy_annotation/test/set_patch_op_test.dart` |
| R2 | equal cyclic carried values hash consistently — the deep-equality gate confirms an equal verdict against `_deepHash` so `==` and `hashCode` cannot diverge | #1563 | unit | DONE | `zorphy_annotation/test/equality_test.dart`, `zorphy_annotation/test/list_patch_op_test.dart`, `zorphy_annotation/test/map_patch_op_test.dart`, `zorphy_annotation/test/set_patch_op_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | scalar carried values keep the established `Object.hash(index, key, value)` composition while collections hash deeply (`_hashableElement`) | #1563 | unit | DONE | `zorphy_annotation/test/list_patch_op_test.dart`, `zorphy_annotation/test/set_patch_op_test.dart` |
| N2 | the scalar fallback preserves argument order for non-collection left operands and the runtime equality caller stays green | #1563 | unit | DONE | `zorphy/test/runtime/equality_evaluated_test.dart` |
| N3 | patch deltas over the changed ops stay green | #1563 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart`, `zorphy_annotation/test/map_patch_delta_test.dart`, `zorphy_annotation/test/set_patch_delta_test.dart` |
