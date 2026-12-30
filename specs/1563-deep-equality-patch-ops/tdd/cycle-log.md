# TDD Cycle Log — #1563 deep equality/hash on element-level patch ops

Issue: arrrrny/zorphy#1563 (G16 oracle audit, bug). The element-level patch
ops `ListAppend`, `ListUpdateAt`, `ListUpsert`, `MapPut`, `SetAdd`, `SetRemove`
compared their carried collection value with shallow `==`/`hashCode` while the
replace-all siblings (`ListReplaceAll`, `MapReplaceAll`, `SetReplaceAll`) used
deep equality. Fix: route the carried value through `ZorroCollections.equals`/
`hash` (deep, cycle/depth-guarded, hash-consistent). `SetReplaceAll` is
deliberately untouched (its own #1462 order-insensitive design).

## Cycle 1 — the six element-level ops compare collection values by deep equality

**RED evidence.** On the unfixed tree, with the regression tests in place
(`list_patch_op_test.dart`, `set_patch_op_test.dart`, and the new
`map_patch_op_test.dart`):

- `cd zorphy_annotation && dart test -j 2 test/list_patch_op_test.dart test/set_patch_op_test.dart test/map_patch_op_test.dart` → `00:02 +15 -8: Some tests failed.` — 8 failures, all in the #1563 groups,
  each `Expected: true` / `Actual: <false>` (the shallow `==` on a nested `[1]`
  element held by two distinct instances — the wire-round-trip shape), e.g.
  `test/list_patch_op_test.dart 81:9`, `test/list_patch_op_test.dart 89:9`,
  `test/list_patch_op_test.dart 104:9`, `test/set_patch_op_test.dart 103:7`,
  `test/set_patch_op_test.dart 111:7`, `test/map_patch_op_test.dart 16:7`,
  plus the nested-depth positives. The #1443 (`ListReplaceAll`) and #1462
  (`SetReplaceAll` / scalar `SetAdd` / `ListUpsert` scalar-hash) tests pass.

**GREEN step.** Each op's carried value now goes through the deep pair:
`ListAppend`/`ListUpdateAt`/`ListUpsert` (`list_patch_op.dart`), `MapPut`
(`map_patch_op.dart`), `SetAdd`/`SetRemove` (`set_patch_op.dart`) use
`ZorroCollections.equals` in `==` and `ZorroCollections.hash` in `hashCode`.
`_hashableElement` in `patch.dart` passes the raw scalar to `Object.hash` and
the deep hash for collections, so scalar hashes keep the established
`Object.hash(index, key, value)` composition (no double-hash) while collection
hashes are deep and consistent with the deep `==`.

**GREEN evidence.**

- `cd zorphy_annotation && dart test -j 2 test/list_patch_op_test.dart test/set_patch_op_test.dart test/map_patch_op_test.dart` → `00:00 +23: All tests passed!`
- `dart test -j 2 test/patch_collections_test.dart test/list_patch_op_test.dart test/set_patch_op_test.dart test/map_patch_op_test.dart test/list_patch_delta_test.dart` → `00:01 +75: All tests passed!` (includes the pre-existing scalar `ListUpsert identity` composition tests)
- `dart test -j 2 test/map_patch_delta_test.dart test/set_patch_delta_test.dart` → `00:00 +23: All tests passed!`
- `dart analyze --fatal-warnings` → `No issues found!`
- `dart format --output=none --set-exit-if-changed <the 7 touched files>` → exit 0
- `bash scripts/check_test_pairing.sh` → OK — baseline clean and shrank-only (the grandfathered `zorphy_annotation/lib/src/map_patch_op.dart` entry removed once its pair existed)
