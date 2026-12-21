# TDD Test List — 1238: union-typed fields keep their sealed type and GraphQL codec

Feature: a field typed as the sealed union root decodes its GraphQL
`__typename` wire through the adapter interface codec, stays assignable to the
sealed root type, and is mock-seedable — instead of having to choose between
the adapter codec and the sealed type. Backfilled from `tdd/cycle-log.md`
cycle 1: this spec landed with a cycle log only, and the repo's
backfill-completeness gate requires a test list beside it (issue #392, scope
B).

## Behaviors → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A field typed as the sealed union root decodes its GraphQL `__typename` wire through the interface codec | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart` (`a union field decodes its GraphQL wire, seeds and stays assignable` — `decode: OK`) | DONE |
| 2 | A rogue `__typename` is rejected | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart` (`a union field decodes its GraphQL wire, seeds and stays assignable` — `rogue: OK`) | DONE |
| 3 | The patch envelope decodes the same field through the interface codec, including collections and a rogue typename | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart` (`a union field decodes its GraphQL wire, seeds and stays assignable` — `patch: OK`, `patch collections: OK`, `patch rogue: OK`) | DONE |
| 4 | The mock seeder seeds the wire-typed field (no `has no seedable value`) | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart` (`a union field decodes its GraphQL wire, seeds and stays assignable` — `mock: OK`) | DONE |
| 5 | The wire-capability matrix pins the union interface probe across all three consumption paths (boundary codec, patch envelope, mock seeder) | `zorphy/test/release/wire_capability_matrix_test.dart` (`union interface codec honors the matrix (zorphy#1238)` → `a union field decodes, patches and seeds through its interface`) | DONE |
