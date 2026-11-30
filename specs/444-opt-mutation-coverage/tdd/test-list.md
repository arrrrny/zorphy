# TDD Test List — 444: opt.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/opt.dart` as the fifth all-file mutation
target and kill every generated mutant without changing production behavior.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | Empty/present construction and nullable extension preserve state | `zorphy/test/runtime/opt_evaluated_test.dart` | DONE |
| 2 | `orElse` and `orElseGet` use fallbacks only when empty | `zorphy/test/runtime/opt_evaluated_test.dart` | DONE |
| 3 | `ifPresent` invokes the consumer exactly once only for present values | `zorphy/test/runtime/opt_evaluated_test.dart` | DONE |
| 4 | `map` transforms present values, skips empty values, and preserves null results | `zorphy/test/runtime/opt_evaluated_test.dart` | DONE |
| 5 | Mutation sweep reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/opt-mutation.xml` | DONE |
| 6 | Runtime suite and aggregate mutation gate remain green | `zorphy/test/runtime/` + CI | PENDING |
