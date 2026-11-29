# TDD Test List — 419: helpers.dart runtime mutation coverage

Feature: correct `lib/src/helpers.dart` (`replaceDollarTypesWithConcrete`) so
the runtime helpers preserve the caller's original generic spacing and emit no
injected spaces. Companion to `specs/419-helpers-runtime-coverage/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | `replaceDollarTypesWithConcrete` preserves the exact spacing of a spaced generic | `zorphy/test/runtime/helpers_evaluated_test.dart` | DONE |
| 2 | A nested generic keeps its inner spacing through the replacement | `zorphy/test/runtime/helpers_evaluated_test.dart` | DONE |
| 3 | No space is inserted where the input argument list had none | `zorphy/test/runtime/helpers_evaluated_test.dart` | DONE |
| 4 | The generic branch actually executes (double-negation guard fixed) | `zorphy/test/runtime/helpers_evaluated_test.dart` | DONE |
| 5 | Full `test/runtime/` suite stays green (no regression, spawn-free) | `zorphy/test/runtime/` | DONE |

## Notes

- The evaluated suite is part of the fast `test/runtime/` scope and spawns no
  child process.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.