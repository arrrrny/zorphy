# TDD Test List — 452: zorphy_wire_mode.dart mutation coverage

Feature: account for `zorphy_annotation/lib/src/zorphy_wire_mode.dart`, which
generates zero mutants, and pin its public policy vocabulary.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | `values` contains `tolerant` then `strict` in declaration order | `zorphy/test/runtime/wire_mode_evaluated_test.dart` | DONE |
| 2 | Enum declarations keep `tolerant` before `strict` | `zorphy/test/runtime/wire_mode_evaluated_test.dart` | DONE |
| 3 | Real sweep reports zero mutants and same-run CI `mutation-out` HTML proves `0 / 0` | CI `mutation_gate` artifact (`.github/workflows/ci.yaml`) | DONE |
| 4 | Aggregate CI includes the new scoped file and stays green | CI | PENDING |
