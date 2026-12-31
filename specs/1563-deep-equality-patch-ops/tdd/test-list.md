# TDD Test List — 1563: deep equality/hash on element-level patch ops

Feature: the element-level patch ops `ListAppend`, `ListUpdateAt`,
`ListUpsert`, `MapPut`, `SetAdd`, `SetRemove` compare their carried collection
value with deep `ZorphyCollections.equals`/`hash` (cycle/depth-guarded,
hash-consistent) instead of shallow `==`, matching the replace-all siblings.
`SetReplaceAll` is deliberately untouched (#1462). RED evidence lives in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `ListAppend`/`ListUpdateAt`/`ListUpsert` compare carried collections by deep equality | `zorphy_annotation/test/list_patch_op_test.dart` | COMPLETE |
| 2 | `MapPut` compares its carried collection value by deep equality | `zorphy_annotation/test/map_patch_op_test.dart` | COMPLETE |
| 3 | `SetAdd`/`SetRemove` compare their carried collection value by deep equality | `zorphy_annotation/test/set_patch_op_test.dart` | COMPLETE |
| 4 | The deep `==`/`hashCode` pair holds for all six ops, including cyclic carried values (hash-gated `_deepEqualsWithHashGate`) | `zorphy_annotation/test/equality_test.dart` | COMPLETE |
| 5 | The deep equality holds through the zorphy runtime path | `zorphy/test/runtime/equality_evaluated_test.dart` | COMPLETE |
| 6 | Delta and base suites stay green under the deep semantics | `zorphy_annotation/test/list_patch_delta_test.dart`, `zorphy_annotation/test/map_patch_delta_test.dart`, `zorphy_annotation/test/set_patch_delta_test.dart`, `zorphy_annotation/test/patch_base_test.dart`, `zorphy_annotation/test/patch_primitives_test.dart`, `zorphy_annotation/test/patch_values_test.dart`, `zorphy_annotation/test/patch_collections_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: cycle 1 RED (8 failures on the unfixed tree) → GREEN
(+23); the follow-up review round (cyclic hash consistency + doc typo) RED
(7 failures) → GREEN (+63), with the duplicated-deep-equal-keys regression
covered in #1551's cycle 3.

## Not in this PR (named, not silently dropped)

- Full mutation sweep of `equality.dart` / the six op files — the merge gate
  owns it; the cycle-log records the slice runs and clean analyze.