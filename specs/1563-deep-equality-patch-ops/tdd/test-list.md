---
feature: 1563-deep-equality-patch-ops
branch: fix/issue-1563
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 8
planned_at: 0e79d384
updated_at: 0e79d384
suite_baseline: green
---
# Test List — 1563: deep equality/hash on element-level patch ops

Backfilled from `tdd/cycle-log.md` (issue #1563, G16 oracle audit bug). The
element-level patch ops `ListAppend`, `ListUpdateAt`, `ListUpsert`, `MapPut`,
`SetAdd`, `SetRemove` compared their carried collection value with shallow
`==`/`hashCode` while the replace-all siblings used deep equality. Fix: route
the carried value through `ZorphyCollections.equals`/`hash` (deep,
cycle/depth-guarded, hash-consistent). `SetReplaceAll` is deliberately
untouched (its own #1462 order-insensitive design). Follow-up (PR #1617) made
the deep comparison hash-gated so a path-sensitive cyclic pair cannot hash
apart.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | `ListAppend`/`ListUpdateAt`/`ListUpsert` compare their carried collection value with deep equality, so a nested `[1]` element held by two distinct instances compares equal | DONE | `zorphy_annotation/test/list_patch_op_test.dart` |
| 2 | `SetAdd`/`SetRemove` compare their carried collection value with deep equality | DONE | `zorphy_annotation/test/set_patch_op_test.dart` |
| 3 | `MapPut` compares its carried collection value with deep equality | DONE | `zorphy_annotation/test/map_patch_op_test.dart` |
| 4 | The deep pair is hash-consistent: equal cyclic carried values hash equally (the #1617 follow-up, via `_deepEqualsWithHashGate` in `equality.dart`) | DONE | `zorphy_annotation/test/equality_test.dart` |

## Evidence

- `cd zorphy_annotation && dart test -j 2 test/list_patch_op_test.dart test/set_patch_op_test.dart test/map_patch_op_test.dart` → 15 red on the base (`+15 -8`), 23 passed on the fix (`+23: All tests passed!`).
- Blast-radius slice with pre-existing `ListReplaceAll`/`SetReplaceAll`/scalar `ListUpsert` composition tests: `+75: All tests passed!`; `dart analyze --fatal-warnings` clean; `bash scripts/check_test_pairing.sh` OK (baseline clean and shrank-only).