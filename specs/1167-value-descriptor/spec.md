---
feature: 1167-value-descriptor
issue: arrrrny/zorphy#1167
title: "A @ZorphyValue node emits an identity-free ZorphyValueDescriptor"
status: implemented
labels: [bug, codegen, zorphy_annotation, descriptor]
---

# Spec — 1167: a descriptor for `@ZorphyValue` nodes

## Problem

`EntityDescriptorGenerator` emitted its registry field and descriptor class only
for emittable `@ZorphyEntity` roots (`_emittable` required the entity archetype,
a principal key and no supertypes). A `@ZorphyValue` node got no descriptor at
all, so a descriptor-driven type registry (`ZfaTypeRegistry` in `zuraffa_core`
accepts `ZorphyEntityDescriptor` only) silently lost it. The concrete case is
`arrrrny/zuraffa_vendure#34`: the Vendure `UpdateAddressInput` input object is
emitted as `@ZorphyValue`, so it had to be dropped from the module's static
descriptor list, and the module test compared counts only.

## Requirements

- **FR-1** `@ZorphyValue` nodes get `static const ZorphyValueDescriptor<Name>
  descriptor = _<Name>Descriptor._();` (family fallbacks: `valueDescriptor`,
  then `$$descriptor`). Every non-generic node of a plain value hierarchy is
  described: sealed root, abstract intermediate and concrete leaf.
- **FR-2** `ZorphyValueDescriptor<T extends ZorphyValueBase>` carries the
  identity-free surface only: `typeName`, `fields`, `toWire`, `fromWire(mode:)`
  and `fieldByPath`. No principal key, patch, index or schema-version members.
- **FR-3** The shared half is its own interface, `ZorphyTypeDescriptor<T extends
  ZorphyPolymorphicBase>`, and `ZorphyEntityDescriptor<T>` implements it, so one
  registry can hold entity and value descriptors through the base.
- **FR-4** A `@ZorphyUnion` (which lowers to the value archetype but implements
  `ZorphyUnionBase`) gets no value descriptor, and neither does a generic value
  node (its static `fromWire` re-declares the type parameters).

## Non-goals (other repos)

`ZfaTypeRegistry` widening its stored type from `ZorphyEntityDescriptor` to
`ZorphyTypeDescriptor` is `arrrrny/zuraffa_core`; this spec ships the zorphy-side
descriptor it registers.

## Acceptance

| ID | Criterion | Evidence |
|----|-----------|----------|
| AC-1 | a value node emits the registry field and the descriptor class | `zorphy/test/runtime/entity_descriptor_generator_test.dart` |
| AC-2 | the value descriptor carries no identity/patch/index members | `zorphy/test/runtime/entity_descriptor_generator_test.dart` |
| AC-3 | every non-generic node of a value hierarchy is described; a union root and a generic node are not | `zorphy/test/runtime/entity_descriptor_generator_test.dart` |
| AC-4 | the emitted descriptor compiles in the real build_runner fixture | `zorphy/test/generation/issue_223_v3_archetypes_e2e_test.dart` |
| AC-5 | entity descriptors remain type descriptors, and a value descriptor is a type descriptor but not an entity descriptor | `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` |
