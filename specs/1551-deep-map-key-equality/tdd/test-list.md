# TDD Test List — 1551: Map keys deep in equality.dart to align with deepHash

Feature: `deepEquality` deep-compares Map keys (not just by spent exact index),
so a key buried behind a spent exact index still falls through to its deep
partner; rebuilt sets compare equal in either argument order; hashing is
independent of key order for maps while list hashing is order-sensitive;
nested maps compare by content; mutual cycles compare and hash. RED evidence
for each cycle lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy_annotation/test/equality_test.dart`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | Spent exact index falls through instead of being re-claimed, and still falls through to its deep partner | `a spent exact index falls through instead of being re-claimed`, `a spent exact index still falls through to its deep partner` | COMPLETE |
| 2 | Rebuilt sets compare equal in either argument order; equal nested values hash equal; map hashing is independent of key order while list hashing is not; a changed nested value changes the hash | `equal rebuilt sets compare equal in either argument order`, `equal nested values hash equal`, `map hashing is independent of key order, list hashing is not`, `a changed nested value changes the hash` | COMPLETE |
| 3 | Mutual cycles compare and hash; nested maps compare by content, not by instance | `mutual cycles compare and hash`, `nested maps compare by content, not by instance` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of `equality.dart`.** The file is graded by the
  merge gate; this PR extends the key/hash-order assertions, not its scope.