---
title: Mock Data and Fixtures
---

Every generated archetype comes with deterministic test data: a
`<Name>MockData` class and, for entities and intents, a `<Name>WireFixtures`
class. Generic archetypes and their descendants are skipped by the emitter, so
they do not receive these classes. Nothing is random and nothing reads a clock,
so the same seed yields the same value on every run and every machine.

```dart
final product = ProductMockData.single(seed: 3);
final many = ProductMockData.list(count: 10);
final patch = ProductMockData.samplePatch();
```

`single({seed, depth})` builds the entity through `fromTrusted`, recursing into
nested contracts at `depth + 1`; depth 8 is still allowed and the guard throws
at depth 9 (`depth > 8`). `list(count:)` walks
`single(seed: index)` in order. For a polymorphic root, `single` rotates over
the concrete leaves (`seed % leaves.length`), so a list is heterogeneous and
each element's principal key (`<field>-<seed>`) is unique.

`<Name>WireFixtures` gives the boundary side: `validMap({seed})` is a wire map
the codec accepts, and `corruptMaps()` returns malformed maps for negative
tests.

## Seeding hints with `@ZorphyMock`

By default a seed is derived from `(seed, field name, field type)`. A
`@ZorphyMock` annotation on a field overrides what that field receives:

```dart
@ZorphyValue()
abstract class $Account {
  String get id;

  @ZorphyMock(preset: 'email')
  String get email;

  @ZorphyMock(example: 'acct_0001')
  String get externalId;
}
```

The reserved presets are `email`, `uuid`, `price` and `url`
(`ZorphyMockPresets`). An unknown preset name falls back to the type-derived
default, and a fitting `example:` takes precedence over a preset (both are only
used when they fit the declared type). The hint changes only the seeded value,
never the generated shape.

## Determinism rules

- Every value is a pure function of `(seed, field name, field type)`.
- Per-field offsets come from the field NAME, not `Object.hashCode` (which is
  seeded per process).
- A union root seeds each leaf through that leaf's own `MockData.single`, so a
  nested contract stays consistent with its own generator.
