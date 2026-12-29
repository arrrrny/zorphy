# TDD Cycle Log — 1445: zorphy patch wire/correctness fixes

Scope: `zorphy_annotation/lib/src/{patch_values,patch_base,patch_wire/wire_value,
patch_wire/op_decode,patch_wire/patch_decode,boundary,map_patch_delta,patch_wire}.dart`.
Each behavior below was reproduced RED on the unfixed tree (the fix stashed),
then made GREEN by the fix. Additional evidence items beyond the issue's
Acceptance checklist are labeled `3c (additional)` / `3b/8a/8b (named-reasoned)`.

## AC2 — `PatchValue.compose` over `PatchSet(null)` (issue #1445)

**RED evidence (commands run, output excerpted):**

- `dart test test/patch_values_test.dart` (source fix stashed):
  `Expected: throws <Instance of 'StateError'> with message: contains 'null'`
  `Actual: <Closure: () => PatchValue<Map<String, int>?>>` — the non-empty delta
  was applied to null instead of throwing a descriptive `StateError`.
  → `00:01 +0 -1: Some tests failed.`
- `dart test test/patch_values_test.dart` (empty-delta case, pre-fix):
  `Expected: return normally` / `Actual: ... threw _TypeError: Null is not a
  subtype of Map<String,int>` — the empty delta still hit the null-target apply.
  → `00:01 +0 -1: Some tests failed.`

## AC3 — `PatchNested.compose` wrapping + `PatchBase.changedPaths` (`is ZorphyPatch`)

**RED evidence:**

- `dart test test/patch_base_test.dart` (fix stashed):
  `Expected: Set:['/payload/k1', '/payload/k2']` / `Actual: Set:['/payload']`
  (and the ListPatchDelta case `Expected: contains '/payload/0'` / `Actual: Set:['/payload']`) —
  a `PatchNested` wrapping a non-PatchBase `ZorphyPatch` lost its leaf pointers.
  → `00:01 +0 -2: Some tests failed.`
- `dart test test/patch_values_test.dart` (fix stashed):
  `Expected: <Instance of 'PatchNested<String, ZorphyPatch<String>>'>` /
  `Actual: <Instance of '_Const'>` — `compose` returned the bare inner patch,
  not a `PatchNested`.
  → `00:01 +0 -2: Some tests failed.`

## 3c (additional evidence item) — `PatchBase.toWire` invoked a `Function`

**RED evidence:**

- `dart test test/patch_base_test.dart` (fix stashed):
  `Expected: throws <Instance of 'ArgumentError'>` /
  `Actual: <Closure: () => Map<String, Object?>>` — the Function value was
  invoked and serialized (`42`) instead of being refused.
  → `00:01 +0 -1: Some tests failed.`

## AC4 — `_mapKey<DateTime>` ISO calendar + compact ISO (`wire_value.dart`)

**RED evidence:**

- `dart test test/patch_wire/wire_value_test.dart` (fix stashed):
  `Expected: null` / `Actual: DateTime:<2020-02-11 ...>` for `'2020-01-42'`
  (silently normalized), for `'20200142'` (compact, day 42), and for
  `'20201311'` (month 13 → `2021-01-11`) — all accepted instead of violations.
  → `00:01 +0 -3: Some tests failed.`

## AC5 — `_listDelta` upsert bounds + `_opsOf`/`_opsPathOf` reserved keys

**RED evidence:**

- `dart test test/patch_wire/op_decode_test.dart` (fix stashed):
  `Expected: null` / `Actual: ListPatchDelta<int>:<...upsert(5, null, 99)>` for
  an upsert index 5 on a length-2 list (decoded instead of rejected).
  → `00:01 +0 -1: Some tests failed.`
- `dart test test/patch_wire/patch_decode_test.dart` (fix stashed):
  `Expected: null` / `Actual: {'entityType': 'Thing'}` (and
  `{'principalKey': 'k1'}`) — a partial envelope was returned as a bare "ops"
  map; and `Expected: '/ops'` / `Actual: ''` from `opsPathOf`.
  → `00:01 +0 -3: Some tests failed.`

## AC6 — `ZorphyBoundaryResult` ergonomics (`boundary.dart`)

**RED evidence:**

- `dart test test/boundary_test.dart` (fix stashed):
  `Expected: contains 'Boundary decode failed'` /
  `Actual: 'Instance of \'BoundaryErr<String>\''` (no `toString`);
  `Expected: throws StateError ... contains 'unknown_field'` /
  `Actual: <Closure: () => String>` (`_describeError` omitted the code);
  `Expected: throws UnsupportedError` / `Actual: <Closure: () => void>`
  (`violations` was mutable);
  `Expected: not <342000356>` / `Actual: <342000356>` (`hashCode` omitted the
  type, colliding `BoundaryErr<int>` with `BoundaryErr<String>`).
  → `00:01 +0 -4: Some tests failed.`

## Named-reasoned evidence items (not in the Acceptance checklist)

- **3b — `PatchBase.toWire` drops explicit null clears:** not changed. The base
  `toWire` deliberately omits null entries (a documented wire convention: a
  null entry means "absence of a change"). Fixing it requires coordinated
  decoder changes and alters the null-as-absence wire semantics, which is
  outside the Acceptance checklist and risks round-trip behaviour.
- **8a — `_mapKeyOf(null)` collides with the string key `'null'`:** not changed.
  It only affects nullable map keys with an explicit null entry (exotic); a fix
  needs a new key-encoding sentinel, which is outside the checklist and risks
  the common string-key path. (Reproduced: `mapKeyOf(null) == mapKeyOf('null')`.)
- **8b — `_mapValue` outer-`before` check:** already correct on the current
  tree — a map with one bad entry returns `null` with 1 violation (verified by
  probe); no change needed.
