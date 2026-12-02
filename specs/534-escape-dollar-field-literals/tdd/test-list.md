# TDD Test List — 534 (PR #540): escape `$`-bearing field names in every emitted literal

Feature: a field name containing `$` (legal in a Dart identifier — `$price`,
`$$all`) must be escaped everywhere an emitter splices it into generated source,
so the generated class compiles. The escape lives in `dartStringLiteral` /
`dartStringContents` (`emission_name_helpers.dart`) and every path routes through
it: fields constants, typed lenses, the JSON-Pointer resolver, the entity
descriptor, the patch envelope, the boundary codec, the mock seeder, and
`toString`. Companion to `specs/534-escape-dollar-field-literals/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | The emitted literals carry the escaped form (`'\$\$all'`) on every path | `zorphy/test/emission/dollar_field_name_escape_test.dart` | DONE |
| 2 | No raw splice of a `$`-bearing field name survives (`name: '$$all'` gone) | `zorphy/test/emission/dollar_field_name_escape_test.dart` | DONE |
| 3 | The composed `$Packed` / `$Money` library compiles clean under `dart analyze --fatal-infos` | `zorphy/test/emission/dollar_field_name_escape_test.dart` | DONE |
| 4 | The `entity_fields_generator` constants escape `$` and the raw splice is gone | `zorphy/test/emission/entity_fields_generator_test.dart` | DONE |

## Notes

- The whole-library acceptance (compose + `dart analyze`) is what makes the test
  see the compile error an emitter's own `contains` row cannot.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.