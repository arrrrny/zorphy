# TDD Test List — 453: zorphy_entity_descriptor.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` and pin its generic
runtime interface.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | A concrete descriptor satisfies every generic interface member | `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` | DONE |
| 2 | `diff` and `applyPatch` preserve argument order and behavior | `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` | DONE |
| 3 | Principal-key, field registry, pointer lookup, and wire round-trip work | `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` | DONE |
| 4 | Conflict intersection and left-to-right patch composition work | `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` | DONE |
| 5 | Equivalent parameter-name mutants are removed without changing the positional API | `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` | DONE |
| 6 | Final sweep kills every remaining generated mutant | `.dart_tool/entity-descriptor-final/mutation-test.xunit.xml` | DONE |
