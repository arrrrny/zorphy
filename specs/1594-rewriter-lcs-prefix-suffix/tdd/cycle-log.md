# TDD Cycle Log — Issue #1594 (bounded Rewriter LCS table)

Issue: arrrrny/zorphy#1594. The migrator's `Rewriter._hunks` built the LCS table over the entire old/new document instead of over the changed middle. A 30k-line document with one localized edit produced the correct hunk but allocated the full 30k x 30k table.

## Cycle 1 — bound the LCS table to the changed middle

**RED evidence (test-mask finding + structural red).** The first pre-fix run added only output-shape tests and passed both cases against commit `db66776d` (`00:36 +2: All tests passed!`), because the old implementation still emitted the correct hunk bytes. The regression was therefore masked against behavior-only assertions. A source-shape pin was added to `zorphy_migrator/test/rewriter_test.dart`; its pre-fix worktree ran only that test:

- `cd zorphy_migrator && dart test -j 2 test/rewriter_test.dart -n "uses trimmed slices"` against `db66776d` → `00:00 +0 -1: Some tests failed.`
- `Expected: contains 'final table = _lcsTable(ma, mb);'`
- `Actual:` the pre-fix `_hunks` implementation containing `final table = _lcsTable(a, b);`

**GREEN step.** `Rewriter._hunks` trims the common prefix and suffix, builds `_lcsTable(ma, mb)` over only the changed middle, then splices the original prefix/suffix lines back into the operations with their original line numbers.

**GREEN evidence.**

- `cd zorphy_migrator && dart test -j 2 test/rewriter_test.dart -n "large localized edit"` → `+3: All tests passed!` (trimmed-source shape, 30k-line hunk, 1k-line prefix/suffix splice).
- `bash scripts/tdd_artifact_gate.sh --base origin/master --head HEAD` → `pass` after this cycle log is added.
