# TDD Test List — 1357: foreign entity `$` spec decoded as a scalar

Feature: a field typed with a FOREIGN entity's `$` spec must be classified as a
nested node and decoded through that entity's own `fromWire`, not as a scalar
with a plain `_boundaryAs` cast (arrrrny/zorphy#1357).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | A `$` spec of a foreign entity records its clean generated wire class as a wire element | `zorphy/test/parser/hierarchy_resolver/node_reader_wire_types_test.dart` | DONE |
| 2 | A foreign entity spec field decodes through `fromWire` and round-trips in strict mode | `zorphy/test/emission/issue_1357_foreign_entity_boundary_test.dart` | DONE |
| 3 | Value and same-phase `$` specs still classify as before — no drift on the refused paths | `zorphy/test/parser/hierarchy_resolver/node_reader_wire_types_test.dart` | DONE |