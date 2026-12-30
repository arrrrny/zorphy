---
feature: 1437-listupsert-append-conflict
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1437: concurrent keyed ListUpsert appends silently overwrite

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | two concurrent keyed appends to a list compose keeping both elements instead of overwriting | #1437 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |
| R2 | concurrent keyed appends report a conflict instead of disjoint `changedPaths` | #1437 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | a new tail element is emitted as `ListAppend` (collection-root path) rather than `ListUpsert` | #1437 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |
| N2 | an in-place keyed update remains a `ListUpsert` reporting its element path | #1437 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |
| N3 | generated patches inherit the append/conflict behavior and round-trip through wire codecs | #1437 | unit | DONE | `zorphy/test/runtime/nested_and_collection_patch_test.dart`, `zorphy/test/emission/patch_three_way_merge_test.dart` |
