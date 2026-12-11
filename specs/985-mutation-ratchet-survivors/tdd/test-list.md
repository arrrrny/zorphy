# TDD Test List — 985: mutation ratchet survivors

Feature: kill every mutant the ratchet measured in the promoted batch, with
assertions that pin the changed behavior instead of a wider allowlist.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A configured `zorphyBuilder` rejects its options; an empty one builds, and the barrel re-exports the contract-test builder | `zorphy/test/runtime/builder_survivors_test.dart` | COMPLETE |
| 2 | The contract-test builder maps `lib/{{}}.dart` to `test/contracts/{{}}_zorphy_contract_test.dart` | `zorphy/test/runtime/zorphy_contract_test_builder_survivors_test.dart` | COMPLETE |
| 3 | Unsupported options are rejected; type overrides keep only non-empty string pairs | `zorphy/test/runtime/zorphy_contract_test_builder_survivors_test.dart` | COMPLETE |
| 4 | The generic-archetype placeholder names generic `$` archetypes only | `zorphy/test/runtime/zorphy_contract_test_builder_survivors_test.dart` | COMPLETE |
| 5 | Header and unclassified-span diff entries carry their exact descriptions | `zorphy/test/runtime/ast_diff_survivors_test.dart` | COMPLETE |
| 6 | The final sweep kills every mutant in the batch | `specs/985-mutation-ratchet-survivors/tdd/cycle-log.md` | COMPLETE |
