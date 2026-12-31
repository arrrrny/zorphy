# TDD Cycle Log — 1591: single-copy apply(), O(N) SetReplaceAll.==, single-prefix ListPatchDelta.diff

Scope: `zorphy_annotation/lib/src/{set_patch_op,list_patch_delta,set_patch_delta,map_patch_delta}.dart`.
Each behavior below was reproduced RED on the unfixed tree (fix stashed), then made GREEN by the fix.
The fix is committed after the RED test commit (`test: add failing regression tests for #1591`).

## AC2 — `SetReplaceAll.==` is O(N) for scalar sets (`set_patch_op.dart`)

**RED evidence (fix stashed), `dart test test/set_patch_op_test.dart`:**
two equal sets of 2000 elements enumerated in opposite orders; the `==` call counter
shows the linear scan. Unfixed:
```
Expected: a value less than <40000>
  Actual: <2001000>
   Which: is not a value less than <40000>
  one membership pass; the O(N^2) scan fails this on unfixed code
→ 00:00 +10 -1: Some tests failed.
```
The old loop copied `other.values` to a `List` and did an O(N) `removeAt` scan per
element (~N²/2 == calls, 2,001,000 for n=2000). Fixed: a length fast-path plus one
hash-membership pass (`remaining.remove(element)`), ~N calls.

## AC3 — `ListPatchDelta.diff` scans the common prefix once (`list_patch_delta.dart`)

**RED evidence (fix stashed), `dart test test/list_patch_delta_test.dart`:**
two 1000-element lists with a 900-long deep-equal prefix and one differing element;
the `==` counter shows the old full scan + prefix loop + full update pass. Unfixed:
```
Expected: a value less than <1500>
  Actual: <2802>
   Which: is not a value less than <1500>
  one prefix scan + one tail scan (O(N)); the old full+prefix+full scan is O(2N+P)
→ 00:00 +26 -2: Some tests failed.
```
The old code ran a separate full `_listEquality.equals` (shallow) scan, then the
prefix loop, then re-scanned every position for the update ops (~2N+P deep/shallow
comparisons, 2,802). Fixed: one prefix scan, and the update loop starts at `prefix`
(positions before it are equal), so each position is compared at most once (~N).

## AC1 — `apply()` allocates one working collection copy per delta regardless of K

### Set / Map (deterministic: count element/key `hashCode` calls)

**RED evidence (fix stashed), `dart test test/set_patch_delta_test.dart` and
`test/map_patch_delta_test.dart`:** a delta of K remove/add (set) or remove/put (map)
ops folded over M/E elements; the counter counts hashing work. Unfixed:
```
set_patch_delta_test.dart:
Expected: a value less than <5000>
  Actual: <161800>     # O(K*M) per-op rebuilds
→ 00:00 +44 -3: Some tests failed.
map_patch_delta_test.dart:
Expected: a value less than <4000>
  Actual: <90600>      # O(K*E) per-op rebuilds
→ 00:00 +49 -4: Some tests failed.
```
The old `apply` called `op.apply` per op, rebuilding the whole collection each time
(161,800 / 90,600 hashes). Fixed: one mutable working copy, K in-place folds
(O(M+K) / O(E+K)); both pass under their bounds.

### List (timing: lists don't hash, so there is no element-count signal)

**RED evidence (fix stashed), benchmark `dart test test/zz_1591_bench_test.dart`**
(500 `updateAt` ops over a 2000-element list, mean ms/call, 30 reps):
```
BEFORE (unfixed): RESULT ms_per_call=4.533 m=2000 k=500
```
The old `apply` allocated a fresh list per op (500 copies). Fixed folds into one
working list; the committed equivalence test (`ListPatchDelta.apply folds into one
working list`) pins the fold's result to the per-op `apply` for all six op kinds
(including upsert past-end-vs-in-range and the keyed remove) and that the target is
not mutated.

**GREEN evidence, same benchmark after the fix:**
```
AFTER (fixed): RESULT ms_per_call=1.300 m=2000 k=500
```
(≈3.5x; the per-op copies are gone — the list ops' shifting dominates the remainder).

## GREEN — full slice on the fixed tree

`dart test -j 2` over the four touched mirror files: `00:00 +54: All tests passed!`
(including all four formerly-red complexity tests and the list apply equivalence).
Caller slice, chunked at the repo's 6-file cap (`scripts/test_slices.sh` rule):
- chunk1 (4 touched + `list_patch_op_test` + `patch_base_test`): `00:01 +62: All tests passed!`
- chunk2 (`patch_collections_test` + `patch_values_test` + `patch_wire/op_decode_test` +
  `set_equality_materialization_test`): `00:00 +54: All tests passed!`
- `dart format --output=none --set-exit-if-changed` on the touched files: clean.
- `dart analyze --fatal-warnings` (zorphy_annotation): `No issues found!`