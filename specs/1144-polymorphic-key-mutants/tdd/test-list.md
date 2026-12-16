---
feature: 1144-polymorphic-key-mutants
branch: feat/issue-1144-key-mutants
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 8
planned_at: 4462ef15
updated_at: 4462ef15
suite_baseline: green
---
# Test List — 1144: the polymorphic class emitter's identity surface, graded

The acceptance behaviors are the eight mutants the sweep reported undetected in
`class_spec_keys.dart`, `class_equality_members.dart` and
`class_misc_helpers.dart`. A row is DONE only when the named test fails on the
mutation it names — proven by the re-sweep in `tdd/cycle-log.md`.

## Acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | A scalar identity's `principalKey` answers its own field, never a one-component record literal | key getter | example | DONE | `test/emission/polymorphic_class_emitter/class_spec_keys_test.dart` |
| A2 | A composite identity is one key record in declaration order, and the entity base takes that record type | composite key | example | DONE | `test/emission/polymorphic_class_emitter/class_spec_keys_test.dart` |
| A3 | A key component is found wherever it sits in the field list, not only as the first field | key component type | example | DONE | `test/emission/polymorphic_class_emitter/class_spec_keys_test.dart` |
| A4 | A computed getter contributes its declared return type to the identity type | computed key | example | DONE | `test/emission/polymorphic_class_emitter/class_spec_keys_test.dart` |
| A5 | A computed getter with no declared type falls back to `String` | computed key | example | DONE | `test/emission/polymorphic_class_emitter/class_spec_keys_test.dart` |
| A6 | An ancestor's field is redeclared in the CHILD's type parameters (`final U value`, not `final T value`) | generic hierarchy | example | DONE | `test/emission/polymorphic_class_emitter/class_spec_keys_test.dart` |
| A7 | The emitted identity helper is `return identical(a, b);` | copyWith sentinel | example | DONE | `test/emission/polymorphic_class_emitter/class_misc_helpers_test.dart` |
| A8 | The emitted equality member is named `operator ==`, and the dead `m.name = '=='` assignment that could not be killed is gone | equality | approval | DONE | `test/golden/entity_and_value_golden_test.dart` |
