# TDD Test List — 1554: nested `Set<T>` in the boundary codec

Feature: the boundary emitter's nested-`Set` element case classified the inner
element without the field's known/wire types, so a `Set<Child>` inner was not
recognized as a node and fell to `_ => null`, emitting raw JSON objects (#1554).
Fix: thread the classification through `encode.dart`/`towire_body.dart`
(encode) and `decode_collections.dart`/`decode.dart` (decode), with matrix rows.

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A `Set<Child>` field encodes/decodes through the node path, not raw JSON | `zorphy/test/release/wire_capability_matrix_test.dart` (matrix rows) | DONE |
| 2 | The classification threads through the encode and decode walks consistently | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |

## Not covered by a test, and why

- None — the nested-Set wire behavior is asserted by the matrix rows.