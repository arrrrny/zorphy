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
