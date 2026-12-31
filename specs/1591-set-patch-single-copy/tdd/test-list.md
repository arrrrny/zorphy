---
feature: 1591-set-patch-single-copy
loop: outside-in
spec_criteria: 3
suite_baseline: green
---
# TDD Test List — 1591: Single-copy patch apply and O(N) diffs

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | set/map/list patch application folds a K-operation delta into one working copy and does not mutate the target | #1591 | unit/performance | DONE | `zorphy_annotation/test/set_patch_delta_test.dart`, `zorphy_annotation/test/map_patch_delta_test.dart`, `zorphy_annotation/test/list_patch_delta_test.dart` |
| A2 | `SetReplaceAll.==` uses at most O(N) scalar set membership work and remains symmetric/runtime-type guarded | #1591 | unit/performance | DONE | `zorphy_annotation/test/set_patch_op_test.dart` |
| A3 | `ListPatchDelta.diff` scans the common prefix once and performs one tail pass | #1591 | unit/performance | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | set and map apply use bounded hash work across a long delta | #1591 | unit/performance | DONE | `zorphy_annotation/test/set_patch_delta_test.dart`, `zorphy_annotation/test/map_patch_delta_test.dart` |
| N2 | list apply equivalence matches per-op apply for all operation kinds and leaves the target untouched | #1591 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |
| N3 | list diff compares common-prefix positions once and starts updates at the first difference | #1591 | unit/performance | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |

## Out of scope

- A repository-wide performance redesign; only the named patch application/diff paths change.
- The benchmark's wall-clock threshold; the committed equivalence test pins behavior without timing drift.

## Verification commands

- `cd zorphy_annotation && dart test -j 2 test/list_patch_delta_test.dart test/map_patch_delta_test.dart test/set_patch_delta_test.dart test/set_patch_op_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
