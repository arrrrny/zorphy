---
feature: 1594-rewriter-lcs-prefix-suffix
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1594: trim Rewriter LCS middle

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `Rewriter._hunks` builds the LCS table over common-prefix/suffix-trimmed slices | #1594 | unit/source shape | DONE | `zorphy_migrator/test/rewriter_test.dart` |
| A2 | a 30k-line document with a localized edit preserves correct hunk bytes and original line positions | #1594 | unit/performance | DONE | `zorphy_migrator/test/rewriter_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | source shape passes `ma/mb` to `_lcsTable` after trimming | #1594 | structural | DONE | `zorphy_migrator/test/rewriter_test.dart` |
| N2 | prefix/suffix splice emits the original 1k-line prefix/suffix with correct line numbers | #1594 | unit | DONE | `zorphy_migrator/test/rewriter_test.dart` |

## Out of scope

- A full migration-suite redesign; only the `_hunks` middle is bounded.
- Wall-clock benchmarking as a CI assertion; the source shape and 30k-line behavior guard the mechanism.

## Verification commands

- `cd zorphy_migrator && dart test -j 2 test/rewriter_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
