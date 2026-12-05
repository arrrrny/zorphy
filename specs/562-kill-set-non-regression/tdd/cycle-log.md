# Cycle Log: Kill-Set Non-Regression Guard

Baseline: master b4ba6ae. Loop mode: test-first (red-green-refactor).


## Cycle 1 — guard + report comparison (A1,A2,A4,A6,A7,A8)
RED: `dart test test/release/kill_set_non_regression_guard_test.dart` → script missing, 4 fail.
GREEN: implemented scripts/check_kill_set_non_regression.sh (per-file killed/total compare;
  total drop=SIMPLIFICATION, killed drop=REGRESSION, missing report=exit 2). Fixed count_total arg
  order and one-testcase-per-line report format. → 7/7 pass.

## Cycle 2 — review fixes (#578): real xunit shape + FR-003 + A3/A5 (A3,A5)
RED: A3/A5 absent; the `_killed` fixture emitted `<failure type="killed">`, a shape
  mutation_test never produces, so the guard's `killed = fail - undet` was always 0
  against real reports (regression branch never fired).
GREEN: `count_killed` now counts testcases with NEITHER a `<failure>` NOR an `<error>`
  child (real killed = bare `<testcase/>`); fixture uses the real shape; added
  `count_assertions` (FR-003: `test(`+`expect(` in the kill-set test files via
  `git grep`) and tests A3 (add/strengthen → exit 0) and A5 (assertions shrink →
  exit 1). → 9/9 pass.

## Cycle 3 — follow-up #608: unit tests U1-U5 (U1,U2,U3,U4,U5)
RED: test-list.md enumerates U1-U5; the file implemented only A1-A8 + ships, so the
  inner behaviors were unpinned (review finding 3, major).
GREEN: added the U1-U5 unit group, each pinning a distinct behavior through the
  guard CLI: U1 `<error>` (blocked) mutants are not counted as killed; U2 a scoped
  file absent from both reports is skipped; U3 the scoped set is the union of
  manifest `<file>` entries, judged per-file; U4 SIMPLIFICATION needs head.total
  STRICTLY below base.total (equal total + fewer killed = REGRESSION); U5 identical
  inputs give byte-identical verdicts. → 14/14 pass.
