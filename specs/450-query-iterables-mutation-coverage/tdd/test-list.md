# TDD Test List — 450: query_iterables.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy_annotation/lib/src/query/query_iterables.dart`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | A null filter returns the original iterable | `zorphy/test/runtime/query_iterables_evaluated_test.dart` | DONE |
| 2 | Equality and inequality filters evaluate real items | `zorphy/test/runtime/query_iterables_evaluated_test.dart` | DONE |
| 3 | A null sort returns an independent list snapshot | `zorphy/test/runtime/query_iterables_evaluated_test.dart` | DONE |
| 4 | Ascending sorting produces ordered output without mutating the source | `zorphy/test/runtime/query_iterables_evaluated_test.dart` | DONE |
| 5 | Descending sorting produces reverse order without mutating the source | `zorphy/test/runtime/query_iterables_evaluated_test.dart` | DONE |
| 6 | The file generates five mutants and the evaluated suite kills all five | `.dart_tool/query-iterables-final-runtime/mutation-test.xunit.xml` | DONE |
