# TDD Test List — 457: archetype.dart mutation coverage

Feature: account for `zorphy/lib/src/archetype.dart`, which generates zero
mutants, and pin its public archetype vocabulary.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | `values` contains entity, value, union, state, and intent in order | `zorphy/test/runtime/archetype_evaluated_test.dart` | DONE |
| 2 | Enum names and indices remain stable | `zorphy/test/runtime/archetype_evaluated_test.dart` | DONE |
| 3 | Real sweep reports zero mutants and same-run HTML proves `0 / 0` | `.dart_tool/archetype-baseline/mutation-test-report.html` | DONE |
| 4 | Aggregate CI includes the new scoped file and stays green | CI | PENDING |
