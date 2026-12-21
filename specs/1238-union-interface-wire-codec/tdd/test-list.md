# TDD Test List — 1238: union-typed fields keep their sealed type and GraphQL codec

Feature: a GraphQL union field is generated as `<Union>GraphqlWire`, the
adapter interface whose static `fromWire` dispatches on `__typename`. The sealed
union root implements that interface AND declares Zorphy's native `fromWire`
(`kind` discriminator), so the field had to choose between the adapter codec and
the sealed root type. `node_reader_types.dart` now records a
`wireInterfaceCodecs` entry when a wire-declaring type directly implements
exactly one non-generic interface that declares its own qualifying `fromWire`,
and every decode path routes through it, casting back to the field type.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The boundary codec decodes a field typed as the sealed root through the interface codec | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart` | DONE |
| 2 | The patch envelope decodes the same field through the interface codec | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart` | DONE |
| 3 | The mock seeder seeds the union root instead of reporting it unseedable | `zorphy/test/generation/issue_1238_union_interface_wire_test.dart` | DONE |
| 4 | The wire-capability matrix pins the same probe across all three consumption paths (`union interface` group) | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |

## Not covered by a test, and why

- The interface-preferred-over-own-codec choice is asserted indirectly: the
  probe decodes `__typename` payloads the native `kind` codec cannot read, so a
  fallback to the type's own codec fails rows 1-4.
