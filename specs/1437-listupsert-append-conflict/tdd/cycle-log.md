# TDD Cycle Log — 1437: concurrent keyed ListUpsert appends silently overwrite

Source: `zorphy_annotation/lib/src/list_patch_delta.dart` (`ListPatchDelta.diffKeyed`)
Tests: `zorphy_annotation/test/list_patch_delta_test.dart`
(all commands run from `zorphy_annotation/`)

---

## Cycle 1 — RED: two concurrent keyed appends lose an element and report no conflict

Repro from issue #1437: base `[x]`; `d1 = diffKeyed([x], [x, a])`,
`d2 = diffKeyed([x], [x, b])`. Today `diffKeyed` emits a `ListUpsert` at the
append index for each, `changedPaths` reports the element pointers `/a` and
`/b`, `conflictingPaths` is empty, and `compose(d1, d2).apply([x])` returns
`[x, b]` — `a` is silently overwritten.

**RED evidence:**

- `dart test -j 2 --reporter expanded test/list_patch_delta_test.dart`
  → `00:00 +7 -2: Some tests failed.`
  - `concurrent keyed appends do not silently overwrite (#1437) compose keeps both appended elements [E]`
    `Expected: ['x', 'a', 'b']`
    `Actual: ['x', 'b']`
    `Which: at location [1] is 'b' instead of 'a'`
  - `concurrent keyed appends do not silently overwrite (#1437) the concurrent appends conflict instead of reading disjoint [E]`
    `Expected: non-empty`
    `Actual: Set:[]`
  - `an in-place keyed update still reports its element path` passes (control:
    an in-place keyed update must keep reporting its element path).

---

## Cycle 2 — GREEN: emit a new tail append as `ListAppend`, not `ListUpsert`

`diffKeyed` now tracks the accumulated list length (removals shrink it to
`surviving`, in-place upserts keep it, appends grow it) and emits a NEW element
past that end as `ListAppend` instead of `ListUpsert`. A `ListAppend` reports
the collection root `''` in `changedPaths` and appends on apply, so two
concurrent appends collide in `conflictingPaths` and composing them keeps
both; an in-place keyed update is still a `ListUpsert` and still reports its
element path. The `changedPaths` doc comment was updated to match.

**GREEN evidence:**

- `dart test -j 2 --reporter expanded test/list_patch_delta_test.dart`
  → `00:00 +10: All tests passed!` (10/10, including the three #1437 tests)
- `dart analyze lib/src/list_patch_delta.dart test/list_patch_delta_test.dart`
  → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on both touched files
  → clean

Sliced regression sweep (the diff's touched-symbol surface, one area per
invocation, `-j 2`):

- `test/list_patch_delta_test.dart` → 10 passed
- `test/patch_collections_test.dart` (pins `changedPaths`/compose for
  hand-built upserts) → 36 passed
- `test/patch_wire_test.dart` + `test/legacy_part_compat_test.dart` → 7 passed
- `zorphy`: `test/runtime/nested_and_collection_patch_test.dart` +
  `test/emission/patch_three_way_merge_test.dart` (generated patches inherit
  the fix via the `zorphy_annotation` path override) → 33 passed

Full suite deferred to the merge gate (`scripts/local_ci.sh`).
