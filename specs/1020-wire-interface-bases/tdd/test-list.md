# TDD Test List — 1020: `toWire()` / `intentDigest()` on the archetype bases

Feature: `ZorphyPolymorphicBase` was a pure marker and `ZorphyIntentBase` could
not answer `intentDigest()` without a `dynamic` cast, so a consumer holding only
the base type had no wire surface. The bases now declare `toWire()` /
`intentDigest()`, which in turn forced the emitter to make a generic archetype's
codec-parameterized `toWire` a valid override and `PatchBase.toWire()` to be a
typed, exhaustive encoder.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `toWire()` and `intentDigest()` are callable through the base types (`ZorphyPolymorphicBase`, `ZorphyIntentBase`), not just the concrete archetype | `zorphy_annotation/test/annotations_test.dart`, `zorphy/test/archetypes/archetypes_test.dart` | DONE |
| 2 | A generic archetype's codec-parameterized `toWire` is a valid override of the no-argument base method (the encoder is a named, optional parameter) and the generated golden matrix compiles | `zorphy/test/audit/v3_golden_matrix_and_structural_guards_test.dart` (via `_golden_matrix_probe.dart`), `zorphy/test/emission/issue_432_copywith_typed_params_test.dart` | DONE |
| 3 | With no encoder, a `T` value that IS an archetype encodes through the runtime guard (`item is ZorphyPolymorphicBase`); a `T` that is not demands an encoder | `zorphy/test/generation/generic_boundary_codec_test.dart`, `zorphy/test/emission/generic_boundary_codec_test.dart` | DONE |
| 4 | A generic hop forwards `depth + 1` and the bound, so a nested/cyclic chain cannot reset the count — it trips `max_depth_exceeded` at the same depth an explicit encoder does | `zorphy/test/enterprise/wire_mode_and_max_depth_test.dart` (`a three-hop generic chain trips maxDepth 2`, `the explicit encoder path is bounded the same way`) | DONE |
| 5 | `PatchBase.toWire()` encodes each non-null patch entry through the exhaustive typed switch (primitives, finite `double`, `Enum`, `DateTime`, `Uri`, `BigInt`, `ZorphyPolymorphicBase`, `PatchBase`, `Iterable`, `Map`) | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 6 | A non-finite `double` (`nan` / `infinity`) and an unsupported type are rejected with `ArgumentError` instead of being JSON-encoded silently | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 7 | Entity/intent descriptors carry the base wire surface and stay implementable by a hand-written double | `zorphy/test/runtime/entity_descriptor_base_compat_test.dart`, `zorphy/test/runtime/entity_descriptor_evaluated_test.dart`, `zorphy_annotation/test/zorphy_entity_descriptor_test.dart`, `zorphy_annotation/test/zorphy_intent_descriptor_test.dart` | DONE |
| 8 | The composer/emitter output for the changed codec surface is byte-pinned and the class-only goldens still analyze clean | `zorphy/test/golden/archetype_composer_golden_test.dart`, `zorphy/test/golden/entity_and_value_golden_test.dart` | DONE |
| 9 | The wire-capability matrix keeps one row per affected path (boundary codec, patch envelope, mock seeder) | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |
| 10 | The public surface change is visible in the committed API golden | `zorphy/api.txt` (`tool/api_summary_regenerate.sh --check` is green) | DONE |

## Not covered by a test, and why

- `zorphy_annotation/lib/src/patch.dart`'s `patchMap` widening to
  `Map<TEnum, Object?>` is asserted through `patch_base_evaluated_test.dart`'s
  typed-entry rows rather than a separate compile-only case; a second fixture
  would assert the same switch arm twice.
- Downstream `zuraffa` compilation is a cross-repo gate (the release strategy's
  "downstream green" step), not a unit test in this package.
