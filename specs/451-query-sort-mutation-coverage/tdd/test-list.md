# TDD Test List — 451: query/sort.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy_annotation/lib/src/query/sort.dart` and pin its direct runtime contract.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Constructors and field extensions preserve ascending/descending direction | `zorphy/test/runtime/query_sort_evaluated_test.dart` | DONE |
| 2 | JSON contains the field name and direction | `zorphy/test/runtime/query_sort_evaluated_test.dart` | DONE |
| 3 | Equal values, including two nulls, compare as zero | `zorphy/test/runtime/query_sort_evaluated_test.dart` | DONE |
| 4 | Comparable values honor both directions and argument order | `zorphy/test/runtime/query_sort_evaluated_test.dart` | DONE |
| 5 | Nulls sort first ascending and last descending | `zorphy/test/runtime/query_sort_evaluated_test.dart` | DONE |
| 6 | Non-comparable values compare as zero; mixed comparable kinds throw `TypeError` | `zorphy/test/runtime/query_sort_evaluated_test.dart` | DONE |
| 7 | The file generates 12 mutants and the evaluated runtime suite kills all 12 | CI `mutation_gate` artifact (`.github/workflows/ci.yaml`) | DONE |
