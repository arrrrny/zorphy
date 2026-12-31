# TDD cycle-log — #1573 pair map (key, value) hashes & BoundaryOk runtimeType hashCode

- Issue: arrrrny/zorphy#1573 (bug, low)
- Branch: `fix/issue-1573` (from `origin/master` @ 0204b01b)
- Packages touched: `zorphy_annotation` (`lib/src/equality.dart`,
  `lib/src/boundary.dart`, `test/equality_test.dart`, `test/boundary_test.dart`)
  and `zorphy` (`test/runtime/equality_evaluated_test.dart` — the two pinned
  expectations in groups `ListEquality.hash` / `MapEquality.hash` encode the
  flat fold and are corrected to the fixed formula; both delegate to
  `_deepHash`, so they are sibling paths of the fix).

## What changed

- `zorphy_annotation/lib/src/equality.dart` — `_deepHashValue` Map branch:
  hash each entry as `Object.hash(deepKeyHash, deepValueHash)` before the
  `Object.hashAllUnordered` fold (pairing restored; matches the entry map
  `zorphyCollectionHash` already used), keeping the per-part clean flags for
  the memo/cycle contract.
- `zorphy_annotation/lib/src/boundary.dart` — `BoundaryOk.hashCode`:
  `Object.hash(runtimeType, value)` instead of `Object.hash(BoundaryOk, value)`,
  consistent with `operator ==`'s runtimeType check.
- `zorphy/test/runtime/equality_evaluated_test.dart` — the two expectations
  that pinned the flat form are corrected to the paired formula (not loosened).

## **RED evidence (command run, output excerpted — pre-fix tree, fix NOT applied):**

- `cd zorphy_annotation && zci run --status /var/tmp/issue-1573-red-status.json --log /var/tmp/issue-1573-red.log -- dart test -j 2 test/equality_test.dart test/boundary_test.dart`
  → exit 1, `00:00 +46 -2: Some tests failed.` Failing (2), genuine output:

- `test/equality_test.dart: pair map (key, value) hashes (issue #1573) reordered map entries produce distinct deep hashes` — `Expected: not <138977697>  Actual: <138977697>`
- `test/boundary_test.dart: BoundaryOk hashCode distinguishes the type argument` — `Expected: not <82774593>  Actual: <82774593>`

All other tests in both files passed on the unfixed tree (46 passed) — the
two failures are the reported defects, exactly.

## **GREEN evidence (command run, output excerpted — fix restored):**

Core slice (after the lib fixes + corrected expectations):
- `cd zorphy_annotation && dart test -j 2 test/equality_test.dart test/boundary_test.dart`
  → `00:00 +48: All tests passed!` — both new regression tests green (the
  two RED failures from the pre-fix run now pass; 46 pre-existing + 2 new).
- `cd zorphy && dart test -j 2 test/runtime/equality_evaluated_test.dart`
  → `00:00 +29: All tests passed!` — the two corrected expectations pass.

Blast-radius slice (mirrors + caller tests + goldens, `-j 2` per invocation,
one area each):
- `zorphy_annotation` (boundary_result_test, legacy_part_compat_test,
  set_equality_materialization_test, zorphy_intent_descriptor_test,
  zorphy_entity_descriptor_test) → `00:00 +50: All tests passed!`
- `zorphy/test/release` (wire_capability_matrix_test,
  downstream_compat_guard_test, generated_amplification_guard_test) →
  `01:41 +27: All tests passed!` (includes the ~70s emitter smoke)
- `zorphy/test/golden` (boundary_codec_golden_test,
  issue_284_generated_defects_test) → `00:01 +45: All tests passed!`

Repo gates:
- `dart format --output=none --set-exit-if-changed <the 5 touched paths>` → clean (FORMAT_CLEAN).
- `dart analyze --fatal-warnings` in `zorphy_annotation` → `No issues found!`.
  In `zorphy`: 100 issues — verified PRE-EXISTING (identical count on pristine
  master via stash; none in any touched file). Not fixed (out of scope, #1184
  owns the full gate).
- Mutation (both files are in `zorphy/mutation-scope.xml`): assertion-based
  verification per the brief's allowed route — the changed lines' only
  reachable mutants are (a) reverting the Map branch to the flat fold and
  (b) restoring `Object.hash(BoundaryOk, value)`; each is exactly what the RED
  run failed on before the fix (equal hashes 138977697 / 82774593), so both
  are killed by the new regression assertions.

Sliced: ran the touched mirrors, the corrected sibling expectations, the
caller/golden slice above; full suite deferred to the merge gate (#1184).