# TDD Cycle Log — #1563 deep equality/hash on element-level patch ops

Issue: arrrrny/zorphy#1563 (G16 oracle audit, bug). The element-level patch
ops `ListAppend`, `ListUpdateAt`, `ListUpsert`, `MapPut`, `SetAdd`, `SetRemove`
compared their carried collection value with shallow `==`/`hashCode` while the
replace-all siblings (`ListReplaceAll`, `MapReplaceAll`, `SetReplaceAll`) used
deep equality. Fix: route the carried value through `ZorphyCollections.equals`/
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
`ZorphyCollections.equals` in `==` and `ZorphyCollections.hash` in `hashCode`.
`_hashableElement` in `list_patch_op.dart` passes the raw scalar to `Object.hash` and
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

---

## Follow-up (review round, PR #1617) — cyclic hash consistency + doc typo

- Findings:
  - `coderabbitai[bot]` (inline, `zorphy_annotation/lib/src/list_patch_op.dart:93`,
    minor · functional correctness): equal cyclic carried values could hash
    apart — `ListAppend(c) == ListAppend(copy)` for `c = [c, 0]` and
    `copy = List<Object?>.of(c)` while the two `hashCode`s differed, breaking
    the `==`/`hashCode` contract for all six element-level ops.
  - `zuraffa-review[bot]` (doc typo): `ZorroCollections` → `ZorphyCollections`
    in the `list_patch_op.dart` doc comment and this cycle log; the
    `_hashableElement` attribution names `list_patch_op.dart`, not `patch.dart`.
- Fix (`zorphy_annotation/lib/src/equality.dart`): the coinductive deep
  comparison is hash-gated through `_deepEqualsWithHashGate` — an equal
  verdict is confirmed against `_deepHash`, the function `hashCode` calls, so
  a path-sensitive cyclic pair whose hashes diverge (a cycle reached through a
  preperiod on one side, at the root on the other; a single-element wrapper
  around a 2-cycle) no longer closes equal. All three deep-equals entry points
  (`ZorphyCollections.equals`, `ListEquality.equals`, `MapEquality.equals`)
  route through the gate; the six element-level ops inherit consistency. A
  non-collection left operand keeps the plain `a == b` fallback so asymmetric
  scalar equality still preserves argument order.
  Doc typo fixed; cycle-log typo and attribution fixed.
- **RED evidence (unfixed tree, regression tests in place):**
  `cd zorphy_annotation && dart test -j 2 test/equality_test.dart test/list_patch_op_test.dart test/map_patch_op_test.dart test/set_patch_op_test.dart`
  → `00:00 +56 -7: Some tests failed.` — 7 failures: both new hash-gate tests
  (`Expected: false / Actual: <true>` at `test/equality_test.dart:387`, `:410`)
  and the cyclic cases for all six ops (`ListAppend`, `ListUpdateAt`,
  `ListUpsert`, `MapPut`, `SetAdd`/`SetRemove`; e.g.
  `test/list_patch_op_test.dart 138:9`, `test/map_patch_op_test.dart 43:7`,
  `test/set_patch_op_test.dart 126:7`).
- **GREEN evidence:**
  `cd zorphy_annotation && dart test -j 2 test/equality_test.dart test/list_patch_op_test.dart test/map_patch_op_test.dart test/set_patch_op_test.dart` → `00:00 +63: All tests passed!`;
  `dart test -j 2 test/equality_test.dart test/set_equality_materialization_test.dart test/patch_collections_test.dart test/list_patch_op_test.dart test/map_patch_op_test.dart test/set_patch_op_test.dart` → `00:00 +106: All tests passed!`;
  `dart test -j 2 test/list_patch_delta_test.dart test/map_patch_delta_test.dart test/set_patch_delta_test.dart test/patch_base_test.dart test/patch_primitives_test.dart test/patch_values_test.dart` → `00:00 +84: All tests passed!`;
  `cd zorphy && dart test -j 2 test/runtime/equality_evaluated_test.dart` → `00:00 +28: All tests passed!` (caller-grep test pinning the scalar fallback argument order);
  `dart analyze --fatal-warnings` → `No issues found!`; `dart format --output=none --set-exit-if-changed` on the six touched Dart files → exit 0.
