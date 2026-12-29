# TDD cycle-log — #1443 hash/equals violations + cycle guards

- Issue: arrrrny/zorphy#1443 (bug, high)
- Branch: `fix/issue-1443` (from `origin/master`)
- Packages touched: `zorphy_annotation` (`lib/src/equality.dart`,
  `lib/src/list_patch_op.dart`, `test/equality_test.dart`,
  `test/list_patch_op_test.dart`, `test-pairing-baseline.txt`)

## What changed

- `zorphy_annotation/lib/src/equality.dart` — `_deepEquals`/`_deepHash` grew
  cycle tracking (identity pairs / active containers) and a depth guard at
  `zorphyWireMaxDepth` (64), mirroring the proven `query/filter.dart`
  pattern; `ListEquality`/`MapEquality`/`ZorphyCollections` route through the
  guarded core; `zorphyCollectionHash`'s Set/Map folds replaced with
  `Object.hashAllUnordered`; the unused `_listEquality`/`_mapEquality`
  constants dropped.
- `zorphy_annotation/lib/src/list_patch_op.dart` — `ListReplaceAll.hashCode`
  now `_listEquality.hash(items)` (deep) instead of the shallow
  `Object.hashAll(items)`, so `==` and `hashCode` agree; the patch deltas
  inherit consistency through their ops.
- New paired test `zorphy_annotation/test/list_patch_op_test.dart` (the
  1:1 pair for `list_patch_op.dart`, un-grandfathered in the baseline), and
  cycle/depth/collision tests appended to `test/equality_test.dart`.

## **RED evidence (command run, output excerpted — pre-fix tree, fix stashed):**

- `cd zorphy_annotation && dart test -j 2 test/equality_test.dart test/list_patch_op_test.dart`
  → `00:00 +22 -8: Some tests failed.` against the unfixed tree; excerpt:

Failing (8), genuine output:

- `ListReplaceAll hash/equals consistency > equal nested lists with distinct
  instances hash equally` — `Expected: <516355985>  Actual: <235934938>`
  (deep `==` true, shallow `hashCode` differed).
- `... > nested list/map parity across ListPatchOp, MapPatchOp and the deltas`
  — `Expected: <173991748>  Actual: <272812277>` (`ListPatchDelta` inherited
  the inconsistent op hash).
- `ZorphyCollections cycle guards > a self-referential list/map/set compares
  and hashes without stack overflow` and `> mutual cycles compare and hash` —
  `Stack Overflow` at `equality.dart 142:1 _deepEquals` /
  `34:12 ListEquality.equals` / `174:62 _setEquals`.
- `ZorphyCollections cycle guards > nesting deeper than zorphyWireMaxDepth ...
  does not stack overflow` — `Stack Overflow` on a 100000-deep acyclic chain.
- `zorphyCollectionHash collision > sets that collide under integer addition
  hash differently` — `Expected: not <69606>  Actual: <69606>`
  (`{1,2,3}` and `{6}` folded to the same weak hash).

## **GREEN evidence (command run, output excerpted — fix restored):**

- `cd zorphy_annotation && dart test -j 2 test/equality_test.dart test/list_patch_op_test.dart test/list_patch_delta_test.dart test/map_patch_delta_test.dart test/patch_collections_test.dart`
  → `00:00 +78: All tests passed!`
- `cd zorphy_annotation && dart analyze`
  → `No issues found!`

The 78-test slice covers every file exercising the changed symbols
(`equality`, `list_patch_op`, both deltas, `patch_collections`); full suite
deferred to the merge gate, per the brief's slicing rule.

## Acceptance parity (1:1 with the issue's Acceptance checklist)

- [x] Use `_listEquality.hash(items)` in `ListReplaceAll.hashCode` and verify
  deep equality/hash consistency across `ListPatchOp`, `MapPatchOp`,
  `ListPatchDelta`, and `MapPatchDelta`. — `list_patch_op_test.dart`
  (both parity tests green; `MapReplaceAll` was already deep, verified).
- [x] Add cycle tracking and depth guarding consistent with
  `zorphyWireMaxDepth` in `ZorphyCollections.equals`/`hash`,
  `ListEquality`, and `MapEquality`. — `equality_test.dart` cycle/depth
  groups green; all three entry points route through the guarded core.
- [x] Replace plain `+` combining in `zorphyCollectionHash` with
  `Object.hashAllUnordered`. — `zorphyCollectionHash` Set/Map branches;
  collision test green.
- [x] Add unit tests for nested list equality/hashCode parity and cyclic
  `List`/`Map`/`Set` inputs. — the new/updated tests above, all green.

## Notes

- The depth cap answers `false` for structures nested past
  `zorphyWireMaxDepth` (safe degradation, no stack overflow); the test asserts
  the no-crash guarantee and the identical short-circuit, not the cap verdict.
- Cyclic equals uses the pair-assumption pattern from `query/filter.dart`;
  the hash uses an active-container sentinel so isomorphic cycles hash equal.

---

## Follow-up (review round 2, #1467) — cross-length cycle equality

- Finding: `zuraffa-review[bot]` on `zorphy_annotation/lib/src/equality.dart:285` —
  `_deepHashValue`'s fixed `_cycleHashSentinel` on re-entry vs
  `_deepCollections`' pair-assumption made a 1-cycle compare EQUAL to a 2-cycle
  while hashing differently (equals/hashCode contract violation).
- Fix: `_deepCollections` now tracks the DFS path as a list and, on re-entry,
  compares both sides' minimal cycle periods (new `_minimalPeriod` helper under
  identity); differing periods answer `false` instead of assuming equal.
  Isomorphic cycles (equal periods) still close equal. Hash unchanged — with
  the verdict corrected, the `a == b => a.hashCode == b.hashCode` invariant
  holds (cross-length is now unequal and hashes differ; same-length isomorphic
  cycles still hash equal).
- **RED evidence (pre-fix tree, new test present):**
  `dart test -j 2 test/equality_test.dart --plain-name "1-cycle"`
  → `Expected: false / Actual: <true>` at `test/equality_test.dart:366`.
- **GREEN evidence (fix restored):**
  `dart test -j 2 test/equality_test.dart test/list_patch_op_test.dart
  test/list_patch_delta_test.dart test/map_patch_delta_test.dart
  test/patch_collections_test.dart` → `00:01 +79: All tests passed!`;
  `dart analyze lib/src/equality.dart` → `No issues found!`
- Full suite deferred to the merge gate, per the brief's slicing rule.

---

## Follow-up (review round 3, #1467) — coderabbit findings A (memo), B (cycle hash wrap), C (DAG memo)

- Findings (coderabbitai[bot], 2026-12-29T07:55:39Z, head d0a0c1c9 — postdates
  the round-2 fixes, so unaddressed):
  - A (minor): the equality memo keyed by pair alone, ignored depth and
    cycle-assumption context, so cached results were reused across depths and
    re-entries and Set/Map equality came out order-dependent (`{a,c,b}` vs
    `{c,e,d}` true one way, false the other).
  - B (minor): a 1-cycle wrapped in a list hashed differently from the cycle
    itself (the sentinel was wrapped one extra level) while `equals` said equal
    — breaking `a == b => a.hashCode == b.hashCode`.
  - C (major): no memo on clean subtrees, so hashing a shared-subtree DAG was
    exponential (2^depth node visits).

- Fix (`zorphy_annotation/lib/src/equality.dart`):
  - A: `_EqMemo` keys entries by `(pair, depth, generation)`; a cycle re-entry
    bumps the generation and clears the memo, and only PURE results (no re-entry
    in the subtree) are stored — no depth-stale or assumption-dependent entry is
    ever reused. `_deepCollections`/`_compareCollections`/`_setEqualsIn` thread
    the memo.
  - B: `_isCycleWrap` + a transparency branch in `_deepHashValue`: an acyclic
    single-element list wrapping a period-1 cycle (transitively) hashes as the
    cycle, fixing the wrap parity while a 1-cycle still differs from a 2-cycle.
    The walk is capped at 64 — an unbounded walk recursed to the stack limit on
    a deep acyclic chain (caught by the existing depth-guard test) and 64
    covers every real wrap (zorphyWireMaxDepth is 64).
  - C: `_HashCtx.cleanMemo` (container + depth -> hash) stores only clean (no
    cycle / no depth-sentinel) subtree hashes, making a shared DAG linear
    instead of exponential.

- **RED evidence (pre-fix tree, new tests present):**
  `cd zorphy_annotation && dart test test/equality_test.dart` →
  - A repro: `Expected: <false> Actual: <true>` (Set symmetry: `equals(left,right)`
    false while `equals(right,left)` true).
  - B: `Expected: <258163484> Actual: <379125264>` (wrapped-cycle hash parity).
  - C: `hashing the shared-subtree DAG did not complete within 15s —
    exponential, clean-subtree memo missing`.
  - (A map-order control passed pre-fix; it guards the fix against a regression.)

- **GREEN evidence (fix restored):**
  `cd zorphy_annotation && dart test test/equality_test.dart test/list_patch_op_test.dart
  test/list_patch_delta_test.dart test/map_patch_delta_test.dart
  test/patch_collections_test.dart -j 2` → `00:00 +83: All tests passed!`;
  `cd zorphy_annotation && dart analyze` → `No issues found!`
  The 83-test slice covers every file exercising the changed symbols
  (`equality`, `list_patch_op`, both deltas, `patch_collections`); full suite
  deferred to the merge gate, per the brief's slicing rule.
