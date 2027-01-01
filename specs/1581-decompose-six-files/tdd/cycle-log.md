# TDD cycle log — #1581 (CQ05): decompose six modules under the 450 LOC ceiling

Issue: arrrrny/zorphy#1581 — "Decompose 6 files approaching the 600-LOC ceiling",
acceptance: all six named modules below 450 LOC with zero public API changes,
and all tests pass without regression.

Six targets: `zorphy/lib/src/cli/entity_creator.dart` (581),
`zorphy_migrator/lib/src/mapping.dart` (549), `zorphy/lib/validator.dart` (544),
`zorphy/lib/src/emission/json_pointer_emitter.dart` (523),
`zorphy/lib/src/cli/entity_creator/field_helpers.dart` (503), and
`zorphy/lib/src/shared_part_builder/builder_core.dart` — which #1501
(`67e98aa2`) had already split into `builder_core_{build,graph,support}.dart`
(393/374/22), so that acceptance item was verified green at the base and left
intact.

## Cycle 1 — RED: the acceptance guard fails on the unfixed tree

Command (pristine base, before any lib split):

- `cd zorphy && dart test -j 2 test/release/cq05_target_modules_loc_test.dart`

**RED evidence:**

→ `00:00 +0 -5: Some tests failed.`

```
00:00 +0 -5: Some tests failed.
  Actual: <581>   zorphy/lib/src/cli/entity_creator.dart
  Actual: <549>   zorphy_migrator/lib/src/mapping.dart
  Actual: <544>   zorphy/lib/validator.dart
  Actual: <523>   zorphy/lib/src/emission/json_pointer_emitter.dart
  Actual: <503>   zorphy/lib/src/cli/entity_creator/field_helpers.dart
```

The `builder_core.dart` monolith item was already green at the base (the file
is gone; its replacement parts are 393/374/22). The five monoliths are 503–581
LOC, all over the 450 ceiling — the exact target defect.

## Green — the split (pure relocation, zero public API change)

Each monolith dropped below 450 by moving cohesive private work into a new
internal `part` (a private extension for methods that touch instance state;
thin real delegators on the owning class for the moved PUBLIC methods, so
`show EntityCreator` importers and the `example/` caller keep resolving them).
Logic lives in the part; the public surface is unchanged.

| file | before | after | new part | pair test |
|---|---|---|---|---|
| `zorphy/lib/src/cli/entity_creator.dart` | 581 | 409 | `entity_creator/entity_generation.dart` (185, createEnum + subtype gen) | `test/cli/entity_creator/entity_generation_test.dart` |
| `zorphy/lib/src/cli/entity_creator/field_helpers.dart` | 503 | 397 | `entity_creator/name_helpers.dart` (112, name helpers) | `test/cli/entity_creator/name_helpers_test.dart` |
| `zorphy_migrator/lib/src/mapping.dart` | 549 | 423 | `mapping_factories.dart` (138, `_parseStaticFactory` + `_annotationExpression`) | `test/mapping_factories_test.dart` |
| `zorphy/lib/validator.dart` | 544 | 382 | `lib/src/validator_principal_key.dart` (173, principal-key cluster) | `test/validator_principal_key_test.dart` |
| `zorphy/lib/src/emission/json_pointer_emitter.dart` | 523 | 315 | `lib/src/emission/json_pointer_resolution.dart` (219, expression builders) | `test/emission/json_pointer_resolution_test.dart` |
| `zorphy/lib/src/shared_part_builder/builder_core.dart` | (split by #1501) | — | `builder_core_{build,graph,support}.dart` (393/374/22, untouched) | existing |

Each new part is registered in `mutation-scope.xml` and carries a paired test
(the pairing gate passes: 10 sources checked, baseline shrank-only).

Re-run the acceptance guard after the split:

- `cd zorphy && dart test -j 2 test/release/cq05_target_modules_loc_test.dart`

```
00:00 +6: All tests passed.
```

## Green — behavior preserved (slices, not the full suite)

Sliced per forklift#1184 (the merge gate owns full suites):

- `dart test -j 2` entity_creator cli + runtime + both new pairs + the
  `show EntityCreator` regression: **180 passed**.
- validator pair + `validator_test.dart`: **48 passed** (5 new principal-key
  cases + 43 existing).
- json_pointer pair + `json_pointer_emitter_test.dart`: **12 passed**
  (subtype fallbacks, exhaustive switches, foreign-receiver throw, round-trips).
- migrator mapping pair + `mapping_test.dart` + `mapping_internal_test.dart`:
  **33 passed** (static-factory re-pointing, `@JsonKey` preservation).
- `test/release/module_size_test.dart` (the repo's ≤600 full scan): green.
- `dart analyze --fatal-warnings`: no errors in any touched file (the residual
  infos are pre-existing in untouched files).
- `dart format --set-exit-if-changed` on all touched paths: clean.
- `bash scripts/check_test_pairing.sh`: OK — 10 sources, baseline shrank-only.
- `bash scripts/tdd_artifact_gate.sh`: pass (this cycle-log carries the RED).

Disclosed not run: the full suite (deferred to the merge gate per #1184), and
the `zorphy/example` package, which needs `zorphy build` to generate its
`.zorphy.dart` parts before its tests load — a pre-existing environmental
step, not a regression from this refactor (the public API the example calls is
preserved and covered by the cli/runtime slices above).