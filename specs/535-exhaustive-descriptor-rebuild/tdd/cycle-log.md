# TDD Cycle Log — 535: exhaustive descriptor rebuild switch + descriptor orphan

Scope: `zorphy/lib/src/emission/entity_descriptor_generator.dart`
(`_rebuild` wildcard, `descriptorClasses()` orphan skip).

Issue #535 tracks the 3 unclassified review findings on PR #488. Finding 1 is a
real generator bug on `master`: `EntityDescriptorGenerator._rebuild` prunes
generic leaves from the `switch (entity)` arms (via `_concreteLeavesBelow`, which
skips `typeParameters.isNotEmpty`) and added **no wildcard**, so a sealed root
with a generic leaf below an intermediate emitted a **non-exhaustive** switch
(`non_exhaustive_switch_expression`). Finding 3(2): a node occupying every
candidate field name (`descriptor` / `entityDescriptor` / `$$descriptor`) got no
registry field but `descriptorClasses()` still emitted an unreachable
`_<Entity>Descriptor` orphan (`unused_element` under `dart analyze`).

## Cycle 1 — RED: new unit test against the unfixed generator

The new `test/runtime/entity_descriptor_generator_test.dart` was run against the
base (unfixed) generator (`entity_descriptor_generator.dart` reverted to
`origin/master`). The wildcard test fails (`does not contain '_ => entity'`) and
the occupied-candidate test fails (the orphan `_CDescriptor` is still emitted).

**RED evidence (command run, output excerpted):**

```bash
dart test test/runtime/entity_descriptor_generator_test.dart
```

  → `00:01 +13 -2: Some tests failed.` against the base (unfixed) generator;
  excerpt:

```text
     Which: does not contain '_ => entity'

  test/runtime/entity_descriptor_generator_test.dart 314:7  main.<fn>.<fn>

00:01 +13 -2: Some tests failed.

Failing tests:
  test/runtime/entity_descriptor_generator_test.dart: EntityDescriptorGenerator a node occupying every candidate gets no field and no orphan class
  test/runtime/entity_descriptor_generator_test.dart: EntityDescriptorGenerator a sealed root rebuilds through a switch over concrete leaves below intermediates, with a wildcard for the pruned generic leaf
```

## Cycle 2 — GREEN: wildcard for the pruned generic leaf + orphan skip

`_rebuild` now adds a `_ => entity` wildcard whenever a generic leaf is pruned
below the root — the same guard `JsonPointerEmitter` bakes in via
`_coversEveryLeaf` — and `descriptorClasses()` skips a node that occupies every
candidate field name so no unreachable `_<Entity>Descriptor` orphan is emitted.
With the fix restored all 15 tests pass.

**GREEN evidence (command run, output excerpted):**

```bash
dart test test/runtime/entity_descriptor_generator_test.dart
```

```text
00:01 +13: EntityDescriptorGenerator fieldByPath tolerates missing slashes and conflictingPaths intersects wire keys
00:01 +14: EntityDescriptorGenerator every emittable entity gets a class and a registry entry
00:01 +15: All tests passed!
```