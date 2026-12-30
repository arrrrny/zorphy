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

(filled after the fix lands and the slice re-runs green)