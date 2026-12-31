# TDD Test List — 1550: cycle + maxDepth guards on the patch wire

Feature: `zorphy_annotation/lib/src/patch_base.dart` `PatchBase._encodeWireValue`
recursed into `Iterable`/`Map` with no depth limit and no active-container
identity set (unlike `ZorphyIntentDigest._canonicalJson` in `intent.dart`), so a
cyclic `List`/`Map` or a payload deeper than `zorphyWireMaxDepth` (64) recursed
without bound and threw `StackOverflowError` on `toWire()` instead of a
deterministic `ArgumentError`. The fix adds the `4a cycle and depth guards on the
patch wire (#1550)` group to
`zorphy_annotation/test/patch_base_test.dart`.

The RED evidence (the four new guard tests failing against the pre-fix encoder)
lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A self-referential list throws `ArgumentError`, not `StackOverflowError` | `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 2 | A mutual `list`↔`map` cycle throws `ArgumentError` | `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 3 | A payload deeper than `zorphyWireMaxDepth` throws `ArgumentError` | `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 4 | Nesting at the accepted bound encodes (pins `depth >` vs `>=`) | `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 5 | A shared subtree is not a cycle and still encodes | `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 6 | A shared `String`-keyed map is not a cycle and still encodes | `zorphy_annotation/test/patch_base_test.dart` | DONE |
| 7 | A shared non-`String`-keyed map is not a cycle and still encodes | `zorphy_annotation/test/patch_base_test.dart` | DONE |

## Not covered by a test, and why

- The guards are encoder-side invariants exercised only through `toWire()` on
  the annotation package; there is no `zorphy` (generator) surface to add a row
  for — the change does not touch generated emission.
