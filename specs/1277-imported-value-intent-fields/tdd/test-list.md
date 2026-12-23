# TDD Test List — 1277: an imported @ZorphyValue is a valid @ZorphyIntent field

Feature: an `@ZorphyIntent` field typed as a `@ZorphyValue` declared in
ANOTHER library is a canonical command payload once the value's generated
class carries the Zorphy wire contract (`toWire` plus a static `fromWire`
returning `ZorphyBoundaryResult<…>`). The consumer may name the `$` spec or the
generated class; the annotation only lives on the spec. A value without a wire
surface stays refused with `ZORPHY_E004`. Companion to
`specs/1277-imported-value-intent-fields/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | An imported `@ZorphyValue` named by its generated class is accepted as an intent field — no `E004` | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` | DONE |
| 2 | An imported `@ZorphyValue` named by its `$` spec is accepted as an intent field — no `E004` | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` | DONE |
| 3 | An imported `@ZorphyValue` whose READABLE generated class carries no wire contract is still refused with `E004` | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` | DONE |
| 4 | The `$` spec spelling records its generated wire class by clean name in `wireElementTypes` | `zorphy/test/parser/hierarchy_resolver/node_reader_types_test.dart` | DONE |
| 4b | A `$` spec whose generated part is unreadable (same-phase output) is accepted from the spec, and its clean name is still recorded in `wireElementTypes` | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`, `zorphy/test/parser/hierarchy_resolver/node_reader_types_test.dart` | DONE |
| 4c | The real builder composes an intent over an imported value whose part is deliberately absent, emitting `Imported.fromWire(` / `toWire(` | `zorphy/test/shared_part_builder_test.dart` | DONE |
| 5 | The composed intent round-trips both spellings, keeps a stable digest, survives a JSON outbox hop, and reports a corrupt nested map by pointer | `zorphy/test/generation/intent_wire_boundary_test.dart` | DONE |
| 6 | The value's own fields are still validated recursively (cycle-guarded), so an imported value carrying an unwireable field stays refused | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` | DONE |

## Notes

- Rows 1–4 resolve real analyzer `DartType`s from two libraries (a contract
  package and an intent that imports it); the annotation/`fromWire` split is
  the real generated shape, not a string shim.
- Rows 4b–4c cover the shape a real build produces: the imported library's
  `.zorphy.dart` part is a same-phase output and unreadable while the intent
  library resolves, so the tests resolve the spec ALONE. Row 4c drives the
  real `zorphySharedPartBuilder` over that fixture.
- Row 5 composes the production emitter output into a program and RUNS it, so
  the imported value is proven to encode, decode and replay through the
  boundary codec rather than merely to resolve.
- Row 6 mirrors the `#606 review` fail-closed rule for a local value with a
  `Duration` field: the imported-value pair keeps the same recursive field
  check, so a wire contract alone never admits an unround-trippable payload.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.
