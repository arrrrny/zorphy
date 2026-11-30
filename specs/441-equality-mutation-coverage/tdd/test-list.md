# TDD Test List — 441: equality.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/equality.dart` as the second all-file
mutation target and kill every generated mutant without changing production
behavior.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | List/map comparators preserve identity, generic runtime-type symmetry, and hash consistency | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |
| 2 | `ListEquality.equals` handles identity, nulls, length, order, and nested collections | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |
| 3 | `ListEquality.hash` handles null/scalars and hashes nested elements recursively in order | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |
| 4 | `MapEquality.equals` handles identity, nulls, length, keys, values, and nested collections | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |
| 5 | `MapEquality.hash` handles null/scalars and hashes entries recursively independent of key order | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |
| 6 | Shallow collection equality/hash preserves list, set, map, scalar, null, and wrapper behavior | `zorphy/test/runtime/equality_evaluated_test.dart` | DONE |
| 7 | Mutation sweep for `equality.dart` reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/equality-mutation.xml` | DONE |
| 8 | Runtime suite and aggregate mutation gate remain green | `zorphy/test/runtime/` + `scripts/mutation_gate.sh` | PENDING |
