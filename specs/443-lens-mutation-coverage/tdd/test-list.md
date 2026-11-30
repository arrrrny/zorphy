# TDD Test List — 443: lens.dart mutation coverage

Feature: account for `zorphy_annotation/lib/src/lens.dart`, which generates zero
mutants, and make the aggregate gate prove that zero-mutant files really ran.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Direct lens preserves path, reads, writes immutably, and keeps siblings | `zorphy/test/runtime/lens_evaluated_test.dart` | DONE |
| 2 | Composed lens concatenates paths and reads through both levels | `zorphy/test/runtime/lens_evaluated_test.dart` | DONE |
| 3 | Composed write updates only the nested leaf | `zorphy/test/runtime/lens_evaluated_test.dart` | DONE |
| 4 | Direct and composed lenses obey put-get, get-put, and put-put | `zorphy/test/runtime/lens_evaluated_test.dart` | DONE |
| 5 | A scoped file absent from xunit passes only with a fresh HTML `0 / 0` row | `zorphy/test/release/mutation_gate_test.dart` | DONE |
| 6 | Nonzero or missing HTML evidence fails closed | `zorphy/test/release/mutation_gate_test.dart` | DONE |
| 7 | `--require-report` verifies full scope on test-only PRs | `zorphy/test/release/mutation_gate_test.dart` | DONE |
| 8 | Real lens sweep reports zero mutants and aggregate CI stays green | `zorphy/.dart_tool/lens-mutation.xml` + CI | PENDING |
