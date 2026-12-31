# TDD Test List — 1563: deep equality/hash on element-level patch ops

Feature: the element-level patch ops `ListAppend`, `ListUpdateAt`, `ListUpsert`,
`MapPut`, `SetAdd`, `SetRemove` compare their carried collection value through
`ZorphyCollections.equals`/`hash` (deep, cycle/depth-guarded, hash-consistent),
matching the replace-all siblings (#1563). `SetReplaceAll` is deliberately
untouched (its own #1462 order-insensitive design).

Backfilled from `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `ListAppend`/`ListUpdateAt`/`ListUpsert` compare carried list values by deep equality | `zorphy_annotation/test/list_patch_op_test.dart` | DONE |
| 2 | `MapPut` compares carried map values by deep equality | `zorphy_annotation/test/map_patch_op_test.dart` | DONE |
| 3 | `SetAdd`/`SetRemove` compare carried set values by deep equality | `zorphy_annotation/test/set_patch_op_test.dart` | DONE |
| 4 | Patch collection ops keep deep equality semantics through the collection helpers | `zorphy_annotation/test/patch_collections_test.dart` | DONE |
| 5 | Deep equality/hash on carried values matches `ZorphyCollections.equals`/`hash` and is hash-consistent | `zorphy_annotation/test/patch_values_test.dart`, `zorphy_annotation/test/patch_primitives_test.dart`, `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 6 | List/map/set patch deltas compare deep equality | `zorphy_annotation/test/list_patch_delta_test.dart`, `zorphy_annotation/test/map_patch_delta_test.dart`, `zorphy_annotation/test/set_patch_delta_test.dart` | DONE |
| 7 | Evaluated runtime equality agrees with the patch-op deep comparison | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the six element-level op cycles.

## Verification commands

- Single test: `dart test -n "<name>" <file>` (from the owning package)