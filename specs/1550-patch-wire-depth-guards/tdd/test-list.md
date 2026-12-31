---
feature: 1550-patch-wire-depth-guards
branch: fix/issue-1550
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 7
planned_at: d1104a83
updated_at: d1104a83
suite_baseline: green
---
# Test List — 1550: cycle + maxDepth guards on the patch wire

Backfilled from `tdd/cycle-log.md` (issue #1550). The defect: `PatchBase._encodeWireValue` recursed into `Iterable`/`Map` with no depth limit and no active-container identity set (unlike `ZorphyIntentDigest._canonicalJson`), so a cyclic `List`/`Map` or a payload deeper than `zorphyWireMaxDepth` (64) threw `StackOverflowError` on `toWire()` instead of a deterministic `ArgumentError`. Fix: thread `depth`/`maxDepth`/`active` through the recursion and route every container through `_enterWireValueContainer`, throwing `ArgumentError` when `depth > maxDepth` or the container is already active, removing it in a `finally` so a shared (non-cyclic) subtree is not mistaken for a cycle.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | A self-referential list throws `ArgumentError`, not `StackOverflowError` | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| 2 | A self-referential map throws `ArgumentError` | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| 3 | A mutual list↔map cycle throws `ArgumentError` | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| 4 | A payload deeper than `zorphyWireMaxDepth` throws `ArgumentError` (message contains `maxDepth`) | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| 5 | Controls: a shared subtree is not a cycle, nesting at the accepted bound encodes, and a shallow payload still encodes | DONE | `zorphy_annotation/test/patch_base_test.dart` |

## Evidence

- `cd zorphy_annotation && dart test test/patch_base_test.dart -j 2` → 4 red on the pre-fix encoder (`+9 -4`), 13 passed on the fix (`+13: All tests passed!`).
- `dart format --output=none --set-exit-if-changed` clean; `dart analyze --fatal-warnings` clean.