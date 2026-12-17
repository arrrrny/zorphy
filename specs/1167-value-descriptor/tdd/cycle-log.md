# TDD Cycle Log — 1167: a descriptor for `@ZorphyValue` nodes

Scope: the descriptor emitter's emittable set and the descriptor family
interfaces.

Files: `zorphy/lib/src/emission/entity_descriptor_generator.dart` and its parts
(`type_helpers.dart`, `field_helpers.dart`, `sections_a.dart`,
`sections_b.dart`), `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart`.

## Cycle 1 — RED: a value node has no descriptor

The new emitter tests were written first and run against the unmodified
sources: `_emittable` still required `ArchetypeKind.entity`, so nothing was
emitted for a value node and every new assertion failed.

```bash
cd zorphy
dart test -j 2 test/runtime/entity_descriptor_generator_test.dart test/emission/entity_descriptor_generator_test.dart
```

**RED evidence:**

  → `00:01 +27 -4: Some tests failed.`

```text
00:01 +24 -2: ... @ZorphyValue a value node emits a value descriptor registry field and class [E]
  Expected: ['$Greeting']
    Actual: _CompactKeysIterable<String>:[]
     Which: at location [0] is _CompactKeysIterable<String>:[] which shorter than expected

00:01 +25 -3: ... @ZorphyValue every non-generic node of a value hierarchy gets a descriptor [E]
  Expected: equals ['$Shape', '$Circle'] unordered
    Actual: _CompactKeysIterable<String>:[]
     Which: has too few elements (0 < 2)

00:01 +27 -4: ... @ZorphyValue a value field occupying `descriptor` moves the registry to `valueDescriptor` [E]
  Null check operator used on a null value

Failing tests:
  test/emission/entity_descriptor_generator_test.dart: ... a value node is described without a key local or key method
  test/runtime/entity_descriptor_generator_test.dart: @ZorphyValue a value field occupying `descriptor` moves the registry to `valueDescriptor`
  test/runtime/entity_descriptor_generator_test.dart: @ZorphyValue a value node emits a value descriptor registry field and class
  test/runtime/entity_descriptor_generator_test.dart: @ZorphyValue every non-generic node of a value hierarchy gets a descriptor
```

## Cycle 2 — GREEN: the identity-free descriptor

`_emittable` now admits non-generic, non-union value nodes (and skips any node
below a generic ancestor), `_descriptorType` answers
`ZorphyValueDescriptor<Name>`, and the descriptor class emits only the shared
surface for a value.

```bash
cd zorphy
dart test -j 2 test/runtime/entity_descriptor_generator_test.dart test/emission/entity_descriptor_generator_test.dart
```

  → `00:01 +31: All tests passed!`

## Cycle 3 — GREEN: the descriptor compiles in the real build_runner fixture

The example fixture carries a `@ZorphyValue` `Greeting` and an `EditDraft`
value; the generated part now declares `_GreetingDescriptor implements
ZorphyValueDescriptor<Greeting>` and the e2e suite's "the generated v3 part
compiles standalone" step analyzes it.

```bash
cd zorphy
dart test -j 1 test/generation/issue_223_v3_archetypes_e2e_test.dart
```

  → `00:01 +14: All tests passed!`

## Cycle 4 — GREEN: the annotation surface and its neighbours

```bash
cd zorphy_annotation
dart test -j 2
```

  → `00:15 +272: All tests passed!` (after regenerating the `api.txt` golden)

```bash
cd zorphy
dart test -j 2 test/emission/archetype_composer_test.dart \
  test/runtime/entity_descriptor_evaluated_test.dart \
  test/emission/composite_principal_key_test.dart \
  test/emission/zorphy_index_emission_test.dart \
  test/emission/intent_descriptor_test.dart \
  test/release/wire_capability_matrix_test.dart
```

  → `01:25 +44: All tests passed!`

```bash
cd zorphy
dart test -j 2 test/release/module_size_test.dart \
  test/emission/archetype_composer_test.dart \
  test/generation/issue_278_cross_library_base_merge_test.dart \
  test/emission/dollar_field_name_escape_test.dart \
  test/emission/issue_972_computed_getter_test.dart \
  test/emission/issue_607_union_leaf_constructor_defaults_test.dart \
  test/emission/issue_1152_object_field_unnecessary_cast_test.dart
```

  → `00:57 +45: All tests passed!`

## Not run

The full `zorphy` suite is deferred to the merge gate (sliced per the fleet
brief, forklift#1184).
