# TDD Test List — 1550: cycle + maxDepth guards on the patch wire

Feature: `PatchBase._encodeWireValue` recursed into `Iterable`/`Map` with no
depth limit and no active-container identity set, so a cyclic `List`/`Map` or a
payload deeper than `zorphyWireMaxDepth` (64) recursed without bound and threw
`StackOverflowError` on `toWire()` instead of a deterministic error (#1550).

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A cyclic `List`/`Map` in a patch value throws a deterministic error instead of `StackOverflowError` | `zorphy_annotation/test/patch_base_test.dart` (group `4a cycle and depth guards on the patch wire (#1550)`) | DONE |
| 2 | A payload deeper than `zorphyWireMaxDepth` is rejected deterministically | `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 3 | Non-cyclic, in-depth payloads still encode exactly (no regression) | `zorphy_annotation/test/patch_base_test.dart` | DONE |

## Not covered by a test, and why

- None — the cycle/depth-guard contract is asserted by the paired patch-base suite.