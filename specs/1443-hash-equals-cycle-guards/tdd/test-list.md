---
feature: 1443-hash-equals-cycle-guards
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1443: hash/equals contract parity + cycle/depth guards

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `ListReplaceAll.hashCode` is deep so `==` and `hashCode` agree across `ListPatchOp`, `MapPatchOp`, and both deltas | #1443 | unit | DONE | `zorphy_annotation/test/list_patch_op_test.dart`, `zorphy_annotation/test/list_patch_delta_test.dart`, `zorphy_annotation/test/map_patch_delta_test.dart`, `zorphy_annotation/test/patch_collections_test.dart` |
| R2 | `ZorphyCollections.equals`/`hash`, `ListEquality` and `MapEquality` track cycles and guard depth at `zorphyWireMaxDepth` without stack overflow | #1443 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
| R3 | `zorphyCollectionHash` uses `Object.hashAllUnordered` for Set/Map folds so colliding sets hash differently | #1443 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
| R4 | nested list/map equality and hashCode parity across patch ops and deltas | #1443 | unit | DONE | `zorphy_annotation/test/list_patch_op_test.dart`, `zorphy_annotation/test/equality_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | cross-length cycles compare unequal (minimal-period check); isomorphic cycles stay equal and hash equally | #1443 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
| N2 | the equality memo keys on `(pair, depth, generation)` and stores only pure results (Set symmetry) | #1443 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
| N3 | a wrapped 1-cycle hashes like the cycle itself; a shared-subtree DAG hashes linearly via the clean-subtree memo | #1443 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
