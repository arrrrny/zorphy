---
feature: 1550-patch-wire-depth-guards
loop: outside-in
spec_criteria: 3
suite_baseline: green
---
# Test List — 1550: cycle and maxDepth guards on the patch wire

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a cyclic `List`/`Map` (self-referential or mutual) throws `ArgumentError` from `toWire()`, never `StackOverflowError` | #1550 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| R2 | a payload deeper than `zorphyWireMaxDepth` throws `ArgumentError` naming the depth bound | #1550 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| R3 | nesting at the accepted bound still encodes and a shared (non-cyclic) subtree is not mistaken for a cycle | #1550 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | a nested patch's encode restarts the guard with its own depth while carrying the active-container set | #1550 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| N2 | a bounded archetype nested inside a container receives the threaded depth instead of depth 0 | #1550 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| N3 | shared String-keyed and non-String-keyed map subtrees encode without a false cycle verdict (`finally` removes each container from the active set) | #1550 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart` |
