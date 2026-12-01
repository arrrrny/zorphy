# TDD Test List — 455: query/filter.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy_annotation/lib/src/query/filter.dart` in the spawn-free runtime suite.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | `always` and `AlwaysMatch` serialize empty and match every item | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 2 | Equality and inequality preserve field/value order, JSON, and matching | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 3 | All four comparable operators preserve boundaries and reject non-comparable values | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 4 | Contains handles strings, iterables, mismatched types, and scalar fallback | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 5 | InList, And, Or, and Not preserve matching and JSON shape | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 6 | Nested handles null, scalar, empty iterable, and any-element matching | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 7 | Has and collection/string/nullable-string extensions construct working filters | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 8 | Every FieldOps and FilterOps factory preserves its operand | `zorphy/test/runtime/query_filter_evaluated_test.dart` | DONE |
| 9 | Final format-aware sweep kills every generated mutant | `.dart_tool/query-filter-final-runtime/mutation-test.xunit.xml` | DONE |
