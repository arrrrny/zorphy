# TDD Test List — 1563: deep equality/hash on element-level patch ops

Feature: element-level patch ops `ListAppend`, `ListUpdateAt`, `ListUpsert`,
`MapPut`, `SetAdd`, `SetRemove` compared their carried collection value with
shallow `==`/`hashCode` while the replace-all siblings used deep equality
(#1563). Fix: route the carried value through `ZorphyCollections.equals`/`hash`
(deep, cycle/depth-guarded, hash-consistent). `SetReplaceAll` deliberately
untouched (its own order-insensitive design).

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The six element-level ops compare carried collection values by deep equality (equal collections patch-equal) | `zorphy/test/runtime/equality_evaluated_test.dart`, `zorphy_annotation/test/equality_test.dart` | DONE |
| 2 | Deep equality stays cycle/depth-guarded and hash-consistent with `_deepHashValue` | `zorphy_annotation/test/equality_test.dart` | DONE |
| 3 | `SetReplaceAll` keeps its order-insensitive design (deliberately untouched) | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |

## Not covered by a test, and why

- None — the deep-equality contract is asserted by the paired equality suites.