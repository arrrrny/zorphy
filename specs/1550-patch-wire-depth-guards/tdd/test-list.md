# TDD Test List — 1550: cycle + maxDepth guards on the patch wire

Feature: `PatchBase._encodeWireValue` recurses into `Iterable`/`Map` with a
depth limit and an active-container identity set, so a cyclic payload or one
deeper than `zorphyWireMaxDepth` (64) fails deterministically instead of
throwing `StackOverflowError`.

Backfilled from `tdd/cycle-log.md` (issue #1550, `fix/issue-1550`).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A cyclic `List`/`Map` through `PatchBase.toWire()` fails deterministically instead of `StackOverflowError` | `zorphy_annotation/test/patch_base_test.dart` (group `4a cycle and depth guards on the patch wire (#1550)`) | DONE |
| 2 | A payload deeper than `zorphyWireMaxDepth` (64) fails deterministically | `zorphy_annotation/test/patch_base_test.dart` (same group) | DONE |
| 3 | Depth/cycle guards leave the normal non-cyclic, shallow wire encoding byte-identical | `zorphy_annotation/test/patch_base_test.dart` (same group) | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the defect and the guard cycles.

## Verification commands

- Single test: `dart test -n "<name>" <file>` (from `zorphy_annotation`)