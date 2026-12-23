# TDD Test List — 1189: pristine base green

Feature: restore `master` to green so the pool's blocked merge tasks can be
requeued (forklift issue #997). Every failure below was pre-existing on
`origin/master` and is repaired surgically, with no behavior change.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Every module of the nine monoliths stays at or under the 350 LOC ceiling | `zorphy/test/release/module_size_test.dart` | COMPLETE |
| 2 | Every scoped mutation source has a measured row in the committed partition table | `zorphy/test/release/mutation_weights_inventory_test.dart` | COMPLETE |
| 3 | The fast mutation scope (`test/runtime/`) carries zero process-spawning files | `zorphy/test/release/mutation_scope_guard_test.dart` | COMPLETE |
| 4 | Every `specs/*/` carries a `tdd/test-list.md` | `zorphy/test/release/tdd_backfill_completeness_test.dart` | COMPLETE |
| 5 | The recorded dependency constraint pins match the packages' pubspecs | `zorphy/test/release/dependency_constraints_unchanged_test.dart` | COMPLETE |

## Cycle 2 rows (master green)

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 6 | The diagnostic-code enum order and the E007 messages match the shipped contract | `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart`, `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 7 | A detached gate test compares the resolved checkout path | `zorphy/test/release/gate_detached_test.dart` | COMPLETE |
| 8 | The hidden wire adapter is not recorded as a codec while the union root stays a nested wire node | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` | COMPLETE |
