# TDD Test List — 1050: no shard is pinned by one over-slice file

Feature: bring every row of `zorphy/mutation-weights.txt` under
`idealSliceMutants = 160` by partitioning the three over-slice sources, then
make the inventory test assert that ceiling repo-wide (issue #1049).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | No scoped source carries more mutants than the ideal slice | `zorphy/test/release/mutation_weights_inventory_test.dart` (`every scoped source stays under the ideal slice`) | RED recorded |
| 2 | The patch-wire partition keeps its facade plus four stage parts | `zorphy/test/release/mutation_weights_inventory_test.dart` (same group) | PASS |

## Supporting verification (not new behavior)

- The existing suites covering the three sources stay green:
  `test/parser/hierarchy_resolver_test.dart`,
  `test/parser/hierarchy_resolver_interfaces_test.dart`,
  `test/emission/polymorphic_patch_emitter_test.dart`,
  `test/runtime/helpers_evaluated_test.dart`,
  `test/runtime/hierarchy_resolver_evaluated_test.dart`,
  `test/runtime/polymorphic_patch_emitter_evaluated_test.dart`.
- The census (`--measure-weights`) is the measurement, not a test: it re-derives
  each row of the table from mutation_test itself.
