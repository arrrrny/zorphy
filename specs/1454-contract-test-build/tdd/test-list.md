---
feature: 1454-contract-test-build
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1454: contract_test/build — required_inputs, State/Intent, Uint8List

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `zorphy_contract_test` declares `required_inputs: [".zorphy.dart"]` so a clean build runs after the generated part exists | #1454 | unit | DONE | `zorphy/test/contract_test/zorphy_build_yaml_test.dart` |
| R2 | the contract extractor recognizes `@ZorphyState`/`@ZorphyIntent` (intent `replaySafe`/`intentName`/`digestFieldNames`) and maps `Uint8List` to `uint8List` | #1454 | unit | DONE | `zorphy/test/contract_test/zorphy_contract_extractor_test.dart`, `zorphy/test/contract_test/zorphy_contract_extractor/field_extraction_test.dart` |
| R3 | the sample builder emits a `Uint8List` pair (`Uint8List.fromList(<int>[...])`) | #1454 | unit | DONE | `zorphy/test/contract_test/sample_value_ast_builder_test.dart` |
| R4 | the emitter emits intent `replaySafe`/`intentDigest` rows and the state mock row, keeping the entity/value-only descriptor gate | #1454 | unit | DONE | `zorphy/test/contract_test/contract_test_ast_emitter_test.dart`, `zorphy/test/contract_test/contract_test_ast_emitter/variant_group_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `includeInDigest`/`isIgnored` are extracted from the `@ZorphyField` annotation and stay independent | #1454 | unit | DONE | `zorphy/test/contract_test/zorphy_contract_extractor/field_extraction_test.dart` |
| N2 | the intent digest map filters `!isIgnored && includeInDigest` and intersects a declared identity | #1454 | unit | DONE | `zorphy/test/contract_test/contract_test_ast_emitter/variant_group_test.dart` |
