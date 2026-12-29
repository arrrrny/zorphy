---
feature: 1518-contract-test-escaping
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1518: contract-test `$`-interpolation escaping

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a user wire name containing `$` (e.g. `$type`) emits an escaped null-row key in the generated contract test so it compiles | #1518 | unit | DONE | `zorphy/test/contract_test/contract_test_escaping_test.dart` |
| R2 | a Dart field name containing `$` (e.g. `price$cents`) emits escaped string/object sample literals that compile | #1518 | unit | DONE | `zorphy/test/contract_test/contract_test_escaping_test.dart` |
| R3 | the raw-string guard pins the remaining raw-less `literalString` call sites by content fingerprint and fails on a reintroduced raw-less call | #1518 | unit | DONE | `zorphy/test/contract_test/raw_string_literal_guard_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | sample value emission is conditional-raw: ordinary samples stay byte-identical while `$` / `\` values are escaped | #1518 | unit | DONE | `zorphy/test/contract_test/sample_value_ast_builder_test.dart` |
| N2 | boundary rows escape the null-row key through the shared `_string` helper | #1518 | unit | DONE | `zorphy/test/contract_test/contract_test_ast_emitter/boundary_rows_test.dart` |
| N3 | the `ast_helpers` `_string` documentation describes conditional-raw sample emission | #1518 | unit | DONE | `zorphy/test/contract_test/contract_test_ast_emitter/ast_helpers_test.dart` |
