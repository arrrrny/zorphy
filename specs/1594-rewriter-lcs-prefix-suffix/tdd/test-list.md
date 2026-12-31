# TDD Test List — 1594: bounded Rewriter LCS table (prefix/suffix trim)

Feature: `Rewriter._hunks` trims the common prefix/suffix and builds the LCS
table over only the changed middle (`_lcsTable(ma, mb)`), then splices the
original prefix/suffix lines back with their original line numbers — a 30k-line
document with one localized edit allocates a bounded table, not 30k x 30k (#1594).

Backfilled from `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The LCS table is built over the trimmed changed middle, not the full document (source-shape pin) | `zorphy_migrator/test/rewriter_test.dart` (group `uses trimmed slices`) | DONE |
| 2 | A large localized edit produces the correct hunk with a bounded table | `zorphy_migrator/test/rewriter_test.dart` (`large localized edit`) | DONE |
| 3 | Prefix/suffix lines are spliced back with their original line numbers | `zorphy_migrator/test/rewriter_test.dart` (`large localized edit`) | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory: the test-mask finding, the
source-shape pin that went red pre-fix, and the trimmed-table GREEN step.

## Verification commands

- Single test: `dart test -j 2 test/rewriter_test.dart -n "<name>"` (from `zorphy_migrator`)