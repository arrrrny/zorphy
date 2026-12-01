# TDD Test List — 456: zorphy_query_predicates.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy_annotation/lib/src/zorphy_query_predicates.dart` in the spawn-free runtime
suite.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Every scalar predicate preserves matching and exact wire maps | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` | DONE |
| 2 | Comparable predicates preserve inclusive/exclusive boundaries | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` | DONE |
| 3 | Contains/startsWith preserve type checks, case sensitivity, and wire options | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` | DONE |
| 4 | And/Or/Not preserve logic, short-circuiting, wire shape, and empty identities | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` | DONE |
| 5 | Nested predicates handle scalar, iterable, null, and resolver-based wire round-trip | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` | DONE |
| 6 | `fromWire` rejects malformed pointers, ops, values, and nested payloads | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` | DONE |
| 7 | Sort preserves direction, null placement, copy semantics, and wire validation | `zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` | DONE |
| 8 | Final format-aware sweep kills every generated mutant | `.dart_tool/query-predicates-final-runtime/mutation-test.xunit.xml` | DONE |
