# TDD Test List — 1173: the v3.9.6 release gate's red tests

Feature: the v3.9.6 release gate aborted on three red `test/release/` tests
(module size, the fast mutation scope, TDD backfill completeness), leaving
master base-red. This list traces each requirement to the test that pins it.

The RED/GREEN evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | FR-1: every module of the nine monoliths is `<= 350` LOC | `zorphy/test/release/module_size_test.dart` | DONE |
| 2 | FR-2: `test/runtime/` has zero process-spawning files and exits 0 | `zorphy/test/release/mutation_scope_guard_test.dart` | DONE |
| 3 | FR-2: the named runtime test (`declared_type_text_evaluated_test.dart`) is green | `zorphy/test/runtime/declared_type_text_evaluated_test.dart` | DONE (does not reproduce; see the cycle log) |
| 4 | FR-2: the fast mutation scope stays structurally bounded | `zorphy/test/release/mutation_scope_guard_test.dart` | DONE |
| 5 | FR-3: every `specs/*/` carries a `tdd/test-list.md` | `zorphy/test/release/tdd_backfill_completeness_test.dart` | DONE |
| 6 | The new emitter part `class_named_constructors.dart` keeps its 1:1 paired asserting test | `zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart` | DONE |

## Not covered by a test, and why

- The module split itself is behavior-preserving; the existing emitter/parser
  slices assert the moved code and the module-size test pins the ceiling.
