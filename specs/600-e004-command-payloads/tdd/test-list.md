# TDD Test List — 600 (PR #606): `ZORPHY_E004` accepts command payloads, fail-closed on raw entities

Feature: `ZORPHY_E004` must distinguish a canonical command payload from a raw
aggregate. A `ZorphyPatch<StandaloneEntity>`, a locally declared `@ZorphyValue`
DTO, and the scalars/enums/`DateTime`/`List`/`Map<String, V>` of those are
command payloads an `@ZorphyIntent` may carry; a raw `@ZorphyEntity` field, and
every shape the boundary codec cannot round-trip, stays fail-closed with a fix
line naming the replacement. Companion to
`specs/600-e004-command-payloads/tdd/cycle-log.md`; RED→GREEN evidence lives
there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | `ZorphyPatch<StandaloneEntity>`, a local `@ZorphyValue` DTO, scalars, enums, `DateTime`, and `List`/`Map<String, V>` of those are accepted intent command payloads — no `E004` | `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` | DONE |
| 2 | A raw `@ZorphyEntity` intent field fails closed through `E004` with the `ZorphyPatch<T>` / `@ZorphyValue` fix line instead of the generic JSON message | `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` | DONE |
| 3 | The shapes with no boundary wire codec (`Duration`, `Uri`, `Set`/`Iterable`, nested collections, generic/hierarchy-leaf patches, imported `@ZorphyValue`) fail closed | `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` | DONE |
| 4 | An accepted command payload round-trips the composed intent wire (`toWire`→`fromWire`) and replays: digest stable, outbox applies | `zorphy/test/generation/intent_wire_boundary_test.dart` | DONE |
| 5 | The `WireKind.patch` row is pinned on the intent surface in the wire-capability matrix, landable with the emitter that consumes it | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |
| 6 | A `DateTime` intent field is encodable (ISO-8601 wire string) rather than flagged `E004` | `zorphy/test/archetypes/decorator_edge_cases_test.dart` | DONE |

## Notes

- Rows 1–3 exercise the REAL resolver over a fixture library, so the allowlist
  and the fail-closed set are asserted against analyzer `DartType`s, not a
  string shim.
- Row 4 composes the emitter output into a program and RUNS it — the
  `ZorphyPatch<T>` payload is proven to compile, encode, decode and replay, not
  merely to resolve.
- Row 6 pins the `DateTime` decision the #606 review settled: `DateTime` is the
  one temporal type with a boundary wire codec (`_Shape.dateTime`, ISO-8601), so
  it stays on the allowlist while `Duration`/`Uri` do not (row 3).
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.
