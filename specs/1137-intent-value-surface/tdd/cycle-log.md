# #1137 — the `@ZorphyIntent` value surface and collection unmodifiability

Follow-up to #1115 / PR #1131: the one acceptance item that PR left open.

## 2026-12-15

### Intent equality / copyWith / lenses / resolver

**RED evidence** (the new #1137 tests, before the implementation):

- `cd zorphy && dart test -j 2 test/emission/intent_emitter_test.dart --name '#1137'` → `00:17 +1 -4: Some tests failed.`
  - `a concrete intent emits value equality and a typed copyWith (#1137) [E]`
  - `Expected: contains 'bool operator ==(Object other)'`
  - `Which: does not contain 'bool operator ==(Object other)'`
  - `an intent leaf compares its whole payload, inherited fields included (#1137) [E]`
  - `Which: does not contain 'this.id == other.id'`
  - `an intent-only library still declares the copyWith sentinel (#1137) [E]`
  - `Which: does not contain 'const Object _sentinel = _ZorphyCopyWithSentinel();'`
  - `a composed intent carries its lens registry, pointer constants and resolver (#1137) [E]`
  - `Which: does not contain 'static const SkuIntentLenses lenses = SkuIntentLenses();'`

**GREEN evidence**:

- `cd zorphy && dart test -j 2 test/emission/intent_emitter_test.dart --name '#1137'` → `00:13 +6: All tests passed!`
  (the sixth test is the compile-and-execute probe: `dart analyze --fatal-infos` on the
  composed intent library, then `dart run` exercising `==`, `hashCode`, content
  equality, `copyWith`, `SkuIntent.lenses.sku` get/set and `resolvePath('/sku')`.)

### Collection unmodifiability across entity/state/value

**RED evidence** (the pre-existing assertions pinned the mutable `Map.of` copy; with
the aligned emitter the slice reports):

- `cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter_test.dart test/golden/issue_284_generated_defects_test.dart test/golden/entity_and_value_golden_test.dart` → `00:19 +45 -6: Some tests failed.`
  - `Which: does not contain 'Map<String, String>.of(headers)'`

**GREEN evidence**:

- `cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter_test.dart test/golden/entity_and_value_golden_test.dart test/emission/intent_descriptor_test.dart test/runtime/json_pointer_emitter_test.dart` → `00:20 +54: All tests passed!`

### Review-fixes round (PR #1138 findings)

**RED evidence** (the regression tests added for the review findings, run against
the unfixed head `6500b919` before the fixes):

- `cd zorphy && dart test -j 2 test/emission/intent_emitter_test.dart test/emission/intent_emitter/class_members_test.dart test/emission/intent_emitter/class_spec_test.dart test/runtime/json_pointer_emitter_test.dart test/emission/json_pointer_emitter_test.dart test/emission/archetype_composer/compose_stages_test.dart` → `00:38 +20 -10: Some tests failed.`
  - `class_members_test.dart: equality routes identity through the shadow-proof helper`
  - `class_members_test.dart: the carrier sentinel is per field shape`
  - `class_spec_test.dart: a sealed root, an abstract dispatch node and final leaves`
  - `intent_emitter_test.dart: a composed generic intent still declares the copyWith sentinel (#1137)`
  - `intent_emitter_test.dart: a mismatched generic intent ancestor is refused (#1137)`
  - `intent_emitter_test.dart: a concrete intent is final and a dynamic field stays dynamic (#1137)`
  - `intent_emitter_test.dart: an intent field named identical still compiles (#1137)`
  - `runtime/json_pointer_emitter_test.dart: a pruned generic leaf also adds the read/write fallbacks`
  - `emission/json_pointer_emitter_test.dart: a pruned generic leaf keeps the subtype read/write fallbacks`
  - (`intent_emitter_test.dart: a generic payload field encodes through the caller encoder (#1115)` is the known pre-existing red, unrelated)
- `cd zorphy && dart test -j 2 test/emission/issue_432_copywith_typed_params_test.dart` → `00:18 +9 -1: Some tests failed.`
  - `a model named <Other>CopyWith is refused at generation (#436)` — the non-intent branch was dropped from the collision guard
- `cd zorphy && dart test -j 2 test/emission/archetype_composer/compose_stages_test.dart --name 'non-intent leaf'` → `Some tests failed.` without the restored non-intent branch

**GREEN evidence**:

- `cd zorphy && dart test -j 2 test/emission/issue_432_copywith_typed_params_test.dart` → `00:18 +10: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/archetype_composer/compose_stages_test.dart test/emission/archetype_composer/compose_tail_test.dart` → `All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/intent_emitter/class_members_test.dart test/emission/intent_emitter/class_spec_test.dart` → `All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/intent_emitter_test.dart test/runtime/json_pointer_emitter_test.dart test/emission/json_pointer_emitter_test.dart` → only the known pre-existing `#1115` failure remains
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD` → `OK — 11 source(s) checked, baseline is clean and shrank-only.` (the nine reviewed sources are now paired and left the baseline)

## #1280 follow-up — collection snapshots for `@ZorphyIntent`

The intent archetype has its own constructor
(`intent_emitter/class_members.dart`) instead of the shared `fromTrusted` seam,
so the #1137 unmodifiable policy never reached it: a `Map`/`List` payload field
was a field formal aliasing the caller's collection, and `intentDigest()`
re-reads those fields, so a mutation after construction re-keys the durable
task. The constructor now takes a declared collection as a plain parameter and
snapshots it in the initializer list under the same policy the polymorphic
emitter applies to every other archetype (`_intentCollectionSnapshot`).

**RED evidence** (the new regression test, run against the unfixed
constructor):

- `cd zorphy && dart test -j 2 test/emission/intent_emitter/class_members_test.dart` → `+2 -1: Some tests failed.`
  - `a collection payload field is snapshotted, never aliased (#1280) [E]`
  - `Expected: contains 'target = Map<String, Object?>.unmodifiable(target)'`
  - the emitted constructor was `ScrapePageIntent({ required this.target, required this.refreshKey, required this.requestSlots, this.tags, });`

**GREEN evidence**:

- `cd zorphy && dart test -j 2 test/emission/intent_emitter/class_members_test.dart` → `+4: All tests passed!`
- `cd zorphy && dart test -j 2 test/runtime/intent_collection_snapshot_test.dart` → `+3: All tests passed!`
- `cd zorphy && dart test -j 1 --timeout 300s test/emission/intent_emitter_test.dart` → `+15: All tests passed!`
- `cd zorphy && dart test -j 2 --timeout 180s test/emission/polymorphic_class_emitter/ test/emission/intent_emitter/` → `+50: All tests passed!`
- `cd zorphy && dart test -j 1 --timeout 300s test/emission/intent_emitter_test.dart test/runtime/intent_emitter_evaluated_test.dart` → `+24: All tests passed!`
- mutation (narrowed oracle, `intent_collection_snapshot_test.dart`): `class_members.dart` → 20 mutants, 3 undetected; all three are pre-existing `_equals`/`_intentDigestMethod`/`_libraryPrefixOf` lines the full runtime suite already killed when this file was swept clean, and every mutant of the new constructor/helper was detected.
