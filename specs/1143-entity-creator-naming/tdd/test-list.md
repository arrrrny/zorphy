---
feature: 1143-entity-creator-naming
branch: docs/issue-1143-cycle-log
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 4462ef15
updated_at: 4462ef15
suite_baseline: green
---
# Test List — 1143: name the entity-creator creation extension for its role

The change is a rename enforced by a mechanical gate, so its "tests" are the
gates themselves plus the suite that proves the renamed extension still does the
same work.

## Acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | No type, mixin, enum or extension name ends `Impl`; the tree's naming policy holds | AGENTS.md rule 8 | gate | DONE | `test/audit/class_name_convention_test.dart` |
| A2 | The entity creator still emits the archetype it did before the rename | entity creation | example | DONE | `test/cli/entity_creator_emission_test.dart` |
| A3 | The renamed extension is private to its part and reaches every call site in the split `entity_creator` modules | #1116 split | compile | DONE | `test/cli/entity_creator_emission_test.dart` |
