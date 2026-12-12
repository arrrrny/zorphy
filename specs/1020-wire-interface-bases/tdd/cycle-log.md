# TDD Cycle Log — 1020: toWire()/intentDigest() on the archetype bases

Scope: `zorphy_annotation/lib/src/archetype_bases.dart` and
`zorphy_annotation/lib/src/patch_base.dart`, plus the emitter that has to keep
generated generic archetypes compiling
(`zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/lib/src/emission/archetype_composer.dart`).

## Cycle 1 — RED: the bases carry no wire surface

`ZorphyPolymorphicBase` was a pure marker, so a consumer holding only the base
type could not call `toWire()`, and `ZorphyIntentBase` could not answer
`intentDigest()` without a `dynamic` cast. Asserting the calls through the
base types is the reproduction.

**RED evidence**

- `cd zorphy_annotation && dart test -j 2 test/annotations_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `test/annotations_test.dart:119:19: Error: The method 'toWire' isn't defined for the type 'ZorphyPolymorphicBase'.`
  - `test/annotations_test.dart:121:21: Error: The method 'intentDigest' isn't defined for the type 'ZorphyIntentBase'.`
- `cd zorphy && dart test -j 2 test/archetypes/archetypes_test.dart`
  → `00:00 +0 -2: Some tests failed.`
  - `test/archetypes/archetypes_test.dart:144:23: Error: The method 'toWire' isn't defined for the type 'ZorphyPolymorphicBase'.`
  - `test/archetypes/archetypes_test.dart:147:18: Error: The method 'intentDigest' isn't defined for the type 'ZorphyIntentBase'.`

## Cycle 2 — GREEN: the bases declare the members

`ZorphyPolymorphicBase.toWire()` and `ZorphyIntentBase.intentDigest()` are
declared; every test double implements them.

```bash
cd zorphy_annotation && dart test -j 2 test/annotations_test.dart
```

```text
00:00 +8: All tests passed!
```

## Cycle 3 — RED: a generic archetype cannot override `toWire()`

Declaring `toWire()` on the base exposed a second defect: a generic archetype's
codec-parameterized `toWire` took its encoder as a REQUIRED positional
parameter, so it was not a valid override, and the generic sealed root of a
pruned hierarchy received no codec at all.

**RED evidence**

- `cd zorphy && dart test -j 2 test/audit/v3_golden_matrix_and_structural_guards_test.dart`
  → `01:17 +1 -1: Some tests failed.`
  - `Expected: <0> Actual: <254>` (the probe compile)
  - `test/audit/_golden_matrix_fixtures.zorphy.dart:1605:24: Error: The method 'GMBox.toWire' has more required arguments than those of overridden method 'ZorphyPolymorphicBase.toWire'.`
  - `test/audit/_golden_matrix_fixtures.zorphy.dart:1753:24: Error: The method 'GMNullableBounded.toWire' has more required arguments than those of overridden method 'ZorphyPolymorphicBase.toWire'.`
- `cd zorphy && dart test -j 2 test/emission/issue_432_copywith_typed_params_test.dart`
  → `00:21 +8 -2: Some tests failed.`
  - `final class AsyncSliceFailed<T> extends AsyncSlice<T>` … `Missing concrete implementation of 'ZorphyPolymorphicBase.toWire'.`
  - `Context: 'ZorphyPolymorphicBase.toWire' is defined here.`

## Cycle 4 — GREEN: optional encoder + runtime archetype guard

The encoder parameter is now named and optional (all added parameters must be
optional to override the no-argument base method). With no encoder, a `T` value
is encoded through `if (item is ZorphyPolymorphicBase) return item.toWire();`
instead of assuming an unbounded `T` implements it. A generic dispatch root's
sealed/abstract nodes declare `toWire()` abstractly and its concrete leaves get
the codec body without encoder parameters.

```bash
cd zorphy && dart test -j 2 test/audit/v3_golden_matrix_and_structural_guards_test.dart
```

```text
01:07 +2: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/emission/issue_432_copywith_typed_params_test.dart
```

```text
00:21 +10: All tests passed!
```

The runtime program in `test/generation/generic_boundary_codec_test.dart` now
also calls the no-argument `toWire()` on a `T` that IS an archetype and checks
the guard encoded it:

```bash
cd zorphy && dart test -j 2 test/generation/generic_boundary_codec_test.dart
```

```text
00:07 +34: All tests passed!
```

## Cycle 5 — RED: `PatchBase.toJson` is `dynamic` and catches everything

The old `Map<String, dynamic> toJson()` / `dynamic _convertToJson(dynamic)` pair
inspected members dynamically under bare `catch (_)` blocks. The replacement
test asserts the typed cases (including `Uri`, `BigInt`, a nested `PatchBase`
and a `ZorphyPolymorphicBase`) plus the two rejections (`double.nan` /
`double.infinity` and an unsupported type), and the test patch no longer
overrides `toWire` with `toJson`.

**RED evidence**

- `cd zorphy && dart test -j 2 test/runtime/patch_base_evaluated_test.dart`
  → `00:00 +0 -2: Some tests failed.`
  - `Context: 'ZorphyPatch.toWire' is defined here.`
  - `The non-abstract class '_TestPatch' is missing implementations for these members: - PatchBase.toWire`

## Cycle 6 — GREEN: exhaustive typed wire encoding

`PatchBase.toWire()` encodes each non-null patch entry through
`_encodeWireValue(Object? value)`, an exhaustive Dart 3 switch (primitives,
finite double, `Enum`, `DateTime`, `Uri`, `BigInt`, `ZorphyPolymorphicBase`,
`PatchBase`, `Iterable<Object?>`, `Map<String, Object?>`, fallback
`ArgumentError`). `patchMap` is `Map<TEnum, Object?>` and `toJson` /
`_convertToJson` are deleted.

```bash
cd zorphy && dart test -j 2 test/runtime/patch_base_evaluated_test.dart test/archetypes/archetypes_test.dart
```

```text
00:00 +40: All tests passed!
```

## No-regression checks

```bash
cd zorphy && dart analyze --fatal-infos lib test
cd zorphy_annotation && dart analyze --fatal-infos .
cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart \
  test/emission/generic_boundary_codec_test.dart \
  test/emission/union_root_factories_and_statics_test.dart \
  test/runtime/collection_element_delta_test.dart
```

- `zorphy` lib+test: **No issues found!**
- `zorphy_annotation`: **No issues found!**
- wire matrix and the generic/union/patch runtime slices: all passed.
