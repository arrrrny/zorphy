# TDD Test List — 824: mutation ratchet survivors

Feature: kill every mutant the ratchet measured in the promoted batch, with
assertions that pin the changed behavior instead of a wider allowlist.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A parametrized container is canonical through its base name | `zorphy/test/runtime/canonical_json_survivors_test.dart` | COMPLETE |
| 2 | A non-canonical type is rejected (the exact-text arm is a membership check, not a negation) | `zorphy/test/runtime/canonical_json_survivors_test.dart` | COMPLETE |
| 3 | The default JSON pointer is `/`-rooted: field name, wire key, explicit path | `zorphy/test/runtime/zorphy_contract_spec_survivors_test.dart` | COMPLETE |
| 4 | A conflict renders its 1-based line, including line 0 → 1 | `zorphy/test/runtime/merge_types_survivors_test.dart` | COMPLETE |
| 5 | The final format-aware sweep kills every generated mutant | `specs/824-mutation-ratchet-survivors/tdd/cycle-log.md` | COMPLETE |
