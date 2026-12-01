# TDD Test List — 534: escape `$` in emitted field literals

Feature: correct `zorphy/lib/src/emission/entity_fields_generator.dart` so a
payload field name containing `$` (a legal Dart identifier — `$$all`, `$price`)
is escaped before it is spliced into the single-quoted `name` / `jsonKey` /
`pointer` string literals. Raw, `name: '$$all'` starts an interpolation the
generated class cannot compile (`Undefined name 'all'`); the new `_literal`
helper routes every spliced name through `replaceAll(r'$', r'\$')`. Companion to
`specs/534-escape-dollar-field-literals/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A `$Packed` node with a field literally named `$$all` emits the escaped literals (`name: '\$\$all'`, `jsonKey: '\$\$all'`, `pointer: '/\$\$all'`) and the raw, non-compiling form is gone | `zorphy/test/emission/entity_fields_generator_test.dart` | DONE |

## Notes

- The RED is the escaped-literal assertion on the `$Packed` / `$$all` fixture:
  against the base (unfixed) emitter it fails with `name: '$$all'` emitted raw.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.