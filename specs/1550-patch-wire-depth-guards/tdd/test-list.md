# TDD Test List — 1550: cycle + maxDepth guards on the patch wire

Feature: `zorphy_annotation/lib/src/patch_base.dart` `_encodeWireValue` threads
`depth`/`maxDepth`/`active` (identity-keyed) through the recursion, throwing
`ArgumentError` on a cycle or a payload deeper than `zorphyWireMaxDepth` (64)
instead of recursing to `StackOverflowError`; a shared (non-cyclic) subtree
still encodes. RED evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A self-referential list throws `ArgumentError`, not `StackOverflowError` | `zorphy_annotation/test/patch_base_test.dart` | COMPLETE |
| 2 | A self-referential map and a mutual list↔map cycle throw `ArgumentError` | `zorphy_annotation/test/patch_base_test.dart` | COMPLETE |
| 3 | A payload deeper than `zorphyWireMaxDepth` throws `ArgumentError` (message contains `maxDepth`) | `zorphy_annotation/test/patch_base_test.dart` | COMPLETE |
| 4 | A shared subtree is not a cycle and still encodes (list and String-keyed / non-String-keyed map arms) | `zorphy_annotation/test/patch_base_test.dart` | COMPLETE |
| 5 | The accepted depth bound does not throw, and a shallow payload still encodes | `zorphy_annotation/test/patch_base_test.dart` | COMPLETE |
| 6 | Wire/values/deltas/primitives and archetype/legacy compat suites stay green | `zorphy_annotation/test/patch_wire/op_decode_test.dart`, `zorphy_annotation/test/patch_values_test.dart`, `zorphy_annotation/test/list_patch_delta_test.dart`, `zorphy_annotation/test/set_patch_delta_test.dart`, `zorphy_annotation/test/patch_collections_test.dart`, `zorphy_annotation/test/patch_primitives_test.dart`, `zorphy_annotation/test/archetype_bases_test.dart`, `zorphy_annotation/test/base_interface_signature_discipline_test.dart`, `zorphy_annotation/test/legacy_part_compat_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: the four guard tests RED on the unfixed encoder
(`StackOverflowError` / no depth bound) and GREEN after threading
`depth`/`maxDepth`/`active` through `_enterWireValueContainer`.

## Not in this PR (named, not silently dropped)

- The line-scoped mutation sweep for `patch_base.dart` — the merge gate owns it
  (`zorphy/mutation-scope.xml`); the cycle-log records the predicted per-mutant
  kills and the sliced green runs.