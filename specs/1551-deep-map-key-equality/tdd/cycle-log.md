# TDD Cycle Log — Issue #1551 (Map keys deep in equality.dart to align with deepHash)

Fixes `arrrrny/zorphy#1551`: `ZorphyCollections.equals` returned `false` for
maps whose keys are collections (`{[1]: 'a'}` vs `{[1]: 'a'}`) because
`_compareCollections` used the shallow `containsKey` (Dart `List`/`Map`/`Set`
`==` is identity) while `_deepHashValue` hashed those keys deeply — an
equals/hashCode contract violation. Fix: keep the O(1) `containsKey` fast path
for scalar keys (`null`/`num`/`String`/`bool`/`Enum`) and fall back to symmetric
consumed-index deep key matching (mirroring `_setEqualsIn`) for non-scalar
keys.

## Cycle 1 — RED: deep map keys report not-equal

**Test-first step.** Added the `ZorphyCollections.equals deep map keys (#1551)`
group to `zorphy_annotation/test/equality_test.dart` (100 lines, 9 tests) and ran
it against unmodified `origin/master` (`4bb94211`) before any `lib/` edit.

**RED evidence (command run, output excerpted):**

- `cd zorphy_annotation && dart test -j 2 test/equality_test.dart`
  → `00:00 +38 -4: Some tests failed.` with exactly these four:
  - `maps with list keys compare equal when the keys deep-equal` →
    `test/equality_test.dart:507:7` — `Expected: true` / `Actual: <false>`
    (the reported defect: `ZorphyCollections.equals({[1]: 'a'}, {[1]: 'a'})`)
  - `maps with map keys compare equal when the keys deep-equal` → `[E]`
  - `nested collection keys (map keyed by map keyed by list)` → `[E]`
  - `a map mixing scalar and collection keys matches correctly` → `[E]`
- The negative controls passed on unfixed code and must keep passing after:
  `scalar-key maps compare and hash correctly (fast path retained)`,
  `large scalar-key map compares equal in bounded time (no O(N^2))`,
  `maps with list keys still distinguish different keys`, and
  `a collection key is not confused with a scalar key` all stayed green.

## Cycle 2 — GREEN: scalar fast path retained + deep key matching

**Fix.** In `zorphy_annotation/lib/src/equality.dart`:
- added `_isScalarKey` (`null`/`num`/`String`/`bool`/`Enum` → intrinsic `==`/hashCode);
- the map branch of `_compareCollections` now keeps `b.containsKey(key)` +
  value compare for scalar keys (O(N) total, unchanged) and routes non-scalar
  keys through a consumed-index deep key scan that pairs each `a` key with one
  distinct `b` key (mirroring `_setEqualsIn`), comparing the paired values.

**GREEN evidence.**

- `cd zorphy_annotation && dart test -j 2 test/equality_test.dart`
  → `00:00 +42: All tests passed!` (all 9 new tests green; 4 pre-existing
  negative controls still green).
- `dart analyze --fatal-warnings` (package-wide, zorphy_annotation) →
  `No issues found!`
- `dart format --output=none --set-exit-if-changed` on the two touched files →
  clean.
- Blast-radius slice: `dart test -j 2 test/equality_test.dart
  test/set_equality_materialization_test.dart test/query/filter_test.dart`
  → `+73: All tests passed!` (set-equality and query-filter callers green).
- zorphy package caller: `dart test -j 2 test/runtime/equality_evaluated_test.dart`
  → `+28: All tests passed!`; `dart analyze --fatal-warnings` in zorphy shows
  the same 73 pre-existing issues with and without this change (verified by
  stash) — none introduced here.
- `sliced: ran zorphy_annotation/test/equality_test.dart,
  set_equality_materialization_test.dart, query/filter_test.dart;
  zorphy/test/runtime/equality_evaluated_test.dart; full suite deferred to the
  merge gate`