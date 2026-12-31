# TDD Test List — 1554: nested `Set<T>` in the boundary codec

Feature: the boundary codec recognizes a nested `Set<Child>` inner element as a
node (using the field's known/wire types) and emits/decodes it as such, instead
of falling to `_ => null` and emitting raw JSON objects (#1554).

Backfilled from `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A nested `Set<Child>` boundary emits node-shaped JSON, not raw objects | `zorphy/test/release/wire_capability_matrix_test.dart` (matrix rows) | DONE |
| 2 | The same nested `Set<Child>` decodes back to the original nested set | `zorphy/test/release/wire_capability_matrix_test.dart` (matrix rows) | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the classification and
threading cycles.

## Verification commands

- Single test: `dart test -n "<name>" <file>` (from `zorphy`)