# TDD Cycle Log — r11 Wave 1A Core Correctness

Wave covering r11 oracle findings `G1`, `G2`, `G3`, `G4`, `G5`, `G7`, `G13`, `TDD1`, and `TDD3`.

## Cycle 1 — Wave 1A RED tests committed before lib/ fixes (7de8bde7)

**RED evidence**:
- `cd zorphy_annotation && dart test -j 2 test/zorphy_query_predicates_test.dart --reporter expanded`
  → `00:00 +30 -1: Some tests failed.` (`rejects asymmetric diamond DAG when deeper branch exceeds maxDepth`)
- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart test/contract_test/zorphy_contract_extractor_helpers_test.dart test/contract_test/zorphy_contract_extractor/field_extraction_test.dart test/parser/hierarchy_resolver_test.dart --reporter expanded`
  → `01:02 +63 -5: Some tests failed.` (sibling nested pointers `G3`/`TDD1`, `@ZorphyField(wireName:)` and `$$` stripping `G4`, non-scalar `includeInDigest`/`ignore` forwarding `G5`, pure inheritance cycles `G7`)
- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver_test.dart --name "E007 dedup" --reporter expanded`
  → `00:11 +0 -1: Some tests failed.` (`Expected: Set:['First', 'Second'], Actual: Set:['First']` — `G13`)
