# TDD Test List — 1238: union-typed fields keep their sealed type and GraphQL codec

Backfilled from `tdd/cycle-log.md` (issue #1243). Every row below is a behavior
the cycle log records RED-then-GREEN; the failing command and output live in the
cycle log.

Feature: a GraphQL union field is generated as `<Union>GraphqlWire`, the adapter
interface whose static `fromWire` dispatches on `__typename`. The sealed union
root implements that interface AND declares Zorphy's native `fromWire` (`kind`
discriminator), so the field had to choose between the adapter codec and the
sealed root type. The resolver now records a `wireInterfaceCodecs` entry when a
wire-declaring type directly implements exactly one non-generic interface that
declares its own qualifying `fromWire`, and prefers the interface over the type's
own codec. The boundary codec, the patch envelope and the intent codec decode
through the interface and cast the value back to the field type.

- Source: `zorphy/lib/src/parser/hierarchy_resolver/node_reader_types.dart`
- Tests: `zorphy/test/generation/issue_1238_union_interface_wire_test.dart`,
  `zorphy/test/release/wire_capability_matrix_test.dart`

## Cycle 1 → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | The boundary codec decodes a union-typed field through its interface codec and casts the value back to the field type (`decode: FAIL` → `decode: OK`) | `issue_1238_union_interface_wire_test.dart` › `a union field decodes its GraphQL wire, seeds and stays assignable` | DONE |
| 2 | The patch envelope decodes the same field through the interface (`patch: FAIL` → green) | `issue_1238_union_interface_wire_test.dart` › `a union field decodes its GraphQL wire, seeds and stays assignable` | DONE |
| 3 | The mock seeder can seed the union-typed field instead of refusing `PriceGraphqlWire` (`mock: FAIL` → green) | `issue_1238_union_interface_wire_test.dart` › `a union field decodes its GraphQL wire, seeds and stays assignable` | DONE |
| 4 | A rogue `__typename` is rejected while the field stays assignable to the sealed root (`rogue: OK`) | `issue_1238_union_interface_wire_test.dart` › `a union field decodes its GraphQL wire, seeds and stays assignable` | DONE |
| 5 | The wire-capability matrix pins the union interface codec across all three consumption paths | `wire_capability_matrix_test.dart` › `union interface codec honors the matrix (zorphy#1238)` (`-n 'union interface'`) | DONE |

## Verification commands

- `cd zorphy && dart test -j 2 test/generation/issue_1238_union_interface_wire_test.dart`
  → `00:18 +1: All tests passed!`
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart -n 'union interface'`
  → `00:23 +1: All tests passed!`
