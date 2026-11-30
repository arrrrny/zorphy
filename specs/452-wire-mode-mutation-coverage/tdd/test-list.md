# TDD Test List — 452: zorphy_wire_mode.dart mutation coverage

Feature: account for `zorphy_annotation/lib/src/zorphy_wire_mode.dart`, which
generates zero mutants, and pin its public policy vocabulary.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | `values` contains `tolerant` then `strict` in declaration order | `zorphy/test/runtime/wire_mode_evaluated_test.dart` | DONE |
| 2 | Enum names and indices remain `tolerant`/0 and `strict`/1 | `zorphy/test/runtime/wire_mode_evaluated_test.dart` | DONE |
| 3 | Real sweep reports zero mutants and same-run HTML proves `0 / 0` | `.dart_tool/wire-mode-baseline/mutation-test-report.html` | DONE |
| 4 | Aggregate CI includes the new scoped file and stays green | CI | PENDING |
