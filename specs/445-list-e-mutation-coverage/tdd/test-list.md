# TDD Test List — 445: List_E.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/List_E.dart` as the sixth all-file
mutation target, kill every generated mutant, and fix defects exposed by the
new behavior tests.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Empty, filled, growable, from, and generate factories preserve list semantics | `zorphy/test/runtime/list_e_evaluated_test.dart` | DONE |
| 2 | Reads, writes, iteration, insertion, removal, clearing, and sorting work | `zorphy/test/runtime/list_e_evaluated_test.dart` | DONE |
| 3 | Map, where, take, and skip return new wrappers without mutation | `zorphy/test/runtime/list_e_evaluated_test.dart` | DONE |
| 4 | Equality compares every position, including duplicates and nulls | `zorphy/test/runtime/list_e_evaluated_test.dart` | DONE |
| 5 | Equal wrappers have equal content-based hashes | `zorphy/test/runtime/list_e_evaluated_test.dart` | DONE |
| 6 | Mutation sweep reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/list-e-mutation.xml` | DONE |
| 7 | Runtime/annotation suites and aggregate CI remain green | `zorphy/test/runtime/` + CI | PENDING |
