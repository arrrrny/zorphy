# TDD Test List — 1167: a descriptor for `@ZorphyValue` nodes

Feature: `EntityDescriptorGenerator` emitted its registry field and descriptor
class only for emittable `@ZorphyEntity` roots, so a `@ZorphyValue` node (the
Vendure `UpdateAddressInput` case, `arrrrny/zuraffa_vendure#34`) silently
vanished from a descriptor-driven type registry. This backfill records the
behavior the shipped implementation asserts.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | FR-1: a value node emits its registry field and descriptor class (`descriptor`, then `valueDescriptor`, then `$$descriptor` as fallbacks) | `zorphy/test/runtime/entity_descriptor_generator_test.dart`, `zorphy/test/emission/entity_descriptor_generator_test.dart` | DONE |
| 2 | FR-2: `ZorphyValueDescriptor` carries the identity-free surface only (`typeName`, `fields`, `toWire`, `fromWire(mode:)`, `fieldByPath`) — no principal key, patch, index or schema-version members | `zorphy/test/runtime/entity_descriptor_generator_test.dart` | DONE |
| 3 | FR-3: the shared half is `ZorphyTypeDescriptor<T extends ZorphyPolymorphicBase>`, implemented by `ZorphyEntityDescriptor<T>` | `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` | DONE |
| 4 | FR-4: a `@ZorphyUnion` root and a generic value node get no value descriptor | `zorphy/test/runtime/entity_descriptor_generator_test.dart` | DONE |
| 5 | AC-1/AC-3: every non-generic node of a value hierarchy (sealed root, abstract intermediate, concrete leaf) is described | `zorphy/test/runtime/entity_descriptor_generator_test.dart` | DONE |
| 6 | AC-4: the emitted descriptor compiles in the real build_runner fixture | `zorphy/test/generation/issue_223_v3_archetypes_e2e_test.dart` | DONE |
| 7 | AC-5: an entity descriptor is still a type descriptor and a value descriptor is a type descriptor but not an entity descriptor | `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` | DONE |

## Not covered by a test, and why

- Widening `ZfaTypeRegistry`'s stored type from `ZorphyEntityDescriptor` to
  `ZorphyTypeDescriptor` is `arrrrny/zuraffa_core` (a declared non-goal here),
  so no test in this repo can assert it.
