# TDD Test List — 1550: cycle + maxDepth guards on the patch wire

Feature: patch serialization rejects cycles (self-referential maps, mutual
list↔map cycles) with `ArgumentError`, encodes shared subtrees (not cycles),
and refuses payloads deeper than `zorphyWireMaxDepth` while still encoding at
the accepted bound. RED evidence for each cycle lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy_annotation/test/patch_base_test.dart` (group
`4a cycle and depth guards`).

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | Cycles throw: self-referential map and mutual list↔map; a shared subtree is not a cycle and still encodes (String-keyed and non-String-keyed) | `a self-referential map throws ArgumentError`, `a mutual list<->map cycle throws ArgumentError`, `a shared subtree is not a cycle and still encodes`, `a shared String-keyed map is not a cycle and still encodes`, `a shared non-String-keyed map is not a cycle and still encodes` | COMPLETE |
| 2 | Depth guard: deeper than `zorphyWireMaxDepth` throws; nesting at the accepted bound encodes (pins `>` vs `>=`); a shallow payload still encodes | `a payload deeper than zorphyWireMaxDepth throws ArgumentError`, `nesting at the accepted bound encodes (pins depth > vs >=)`, `a shallow payload still encodes (control)` | COMPLETE |
| 3 | Element paths and Function refusal: nested map/list deltas report element/index paths, a plain field reports just the field, and a Function value is refused instead of invoked | `a PatchNested wrapping a MapPatchDelta reports element paths`, `a PatchNested wrapping a ListPatchDelta reports index paths`, `a plain (non-nested) field still reports just the field path`, `a whole-value map delta on a plain field reports the field`, `toWire refuses a Function value instead of invoking it`, `a non-function value still encodes normally (control)` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of `patch_base.dart`.** The file is graded by the
  merge gate; this PR extends the cycle/depth assertions, not its scope.