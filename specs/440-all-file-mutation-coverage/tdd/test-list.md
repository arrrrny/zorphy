# TDD Test List — all-file mutation rollout, file 1

Feature: add `zorphy_annotation/lib/src/boundary.dart` to the mutation scope and
prove every generated mutant is killed without changing production behavior.

Companion: `specs/440-all-file-mutation-coverage/plan.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | `BoundaryOk` reports success and preserves nullable values | `zorphy/test/runtime/boundary_result_evaluated_test.dart` | DONE |
| 2 | `BoundaryErr` reports failure and exposes an empty value | `zorphy/test/runtime/boundary_result_evaluated_test.dart` | DONE |
| 3 | `fold` invokes exactly the matching callback and returns its value | `zorphy/test/runtime/boundary_result_evaluated_test.dart` | DONE |
| 4 | `getOrThrow` returns success and describes zero, one, and many violations exactly | `zorphy/test/runtime/boundary_result_evaluated_test.dart` | DONE |
| 5 | `BoundaryOk`, `BoundaryErr`, and `FieldViolation` equality and hashing include every field and preserve generic symmetry | `zorphy/test/runtime/boundary_result_evaluated_test.dart` | DONE |
| 6 | Mutation sweep for `boundary.dart` reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/boundary-mutation.xml` | DONE |
| 7 | Existing runtime scope and aggregate mutation gate remain green | `zorphy/test/runtime/` + `scripts/mutation_gate.sh` | PENDING |

## Notes

- The new tests live in the spawn-free `test/runtime/` scope.
- The mutation job must resolve `zorphy_annotation` from the local checkout so
  mutations of `../zorphy_annotation/lib/src/boundary.dart` are exercised.
