# TDD Cycle Log — Issue #1765 (nested descriptor chain emits unnecessary `as Object?`)

The zorphy nested-chain write bridge `_nestedChainSet`
(`zorphy/lib/src/emission/entity_descriptor_generator.dart`) emitted a literal
`value as $leafType` cast with no narrowing check. For a leaf declared
`Object?` that produced `value as Object?` on the generated part — an
`unnecessary_cast` that fails `dart analyze --fatal-infos`. Reproduced by
regenerating the vendure slice (zuraffa_codegen's full GraphQL fixture): the
generated `collection.zorphy.dart` emitted
`parent: entity.parent!.copyWith(meta: value as Object?)` (91 parts, 1 cast).
Fix: route the cast through `helpers.narrowingCast`, which already skips a
top-typed target; the sibling `_nestedSetter` already used it. A narrowing
cast to a non-top type (e.g. `String`) is unchanged.

---

## Cycle 1 — RED: the regression test fails on the unfixed tree

**Test-first step.** Committed `zorphy/test/emission/entity_descriptor_nested_object_cast_test.dart`
first (commit `f9f50ae6`), before any `lib/` edit. The test builds a throwaway
package through the real zorphy pipeline (path-overridden `zorphy`/`zorphy_annotation`)
with a nullable self-referencing container carrying an `Object?` leaf (`meta`)
and a `String` leaf (`name`), then asserts the generated part does not contain
`as Object?` and still contains `as String`.

**RED evidence (commands run, unfixed tree `f96ee166`):**

```
$ cd zorphy && dart test -j 2 test/emission/entity_descriptor_nested_object_cast_test.dart
  the nested bridge for the Object? leaf `/parent/meta` emitted an unnecessary
  `value as Object?` cast (#1765)
  ...
  parent: entity.parent!.copyWith(meta: value as Object?),
→ 01:56 +0 -1: Some tests failed.
```

Independent end-to-end reproduction (full vendure regeneration with the
unfixed local zorphy, `/var/tmp/zuraffa_codegen-1765` scratch test):
`lib/types/collection.zorphy.dart:3477:61 - Unnecessary cast ... - unnecessary_cast`.

## Cycle 2 — GREEN: fix implemented, test passes, slice clean, vendure clean

**Implementation.** One line in `_nestedChainSet`:
`var inner = 'value as $leafType';` → `var inner = helpers.narrowingCast('value', leafType);`
(commit `061118b6`). `narrowingCast` (helpers/field_cast.dart, already used by
`_nestedSetter` and the flat patch paths) returns the operand unchanged when the
target cannot narrow (`Object?`), so the redundant cast is never emitted;
non-top targets still narrow identically.

**GREEN evidence (commands run):**

- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_nested_object_cast_test.dart`
  → `02:50 +1: All tests passed!` (and still green after `dart format`).
- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart`
  → `00:01 +11: All tests passed!` (existing nested-chain generator tests
  unaffected, incl. multi-level nullable chains).
- `cd zorphy && dart analyze --fatal-warnings lib/src/emission/entity_descriptor_generator.dart`
  → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on both touched files → clean.

**End-to-end (full vendure regeneration with the fixed emitter):**
91 generated parts, `as Object?` count 0 / 91 (was 1),
`unnecessary_cast count: 0`. (The scratch throwaway's residual
`unnecessary_import` infos are on the hand-written archetype inputs — a
throwaway artifact from adding `zuraffa_core`, not generated output and not
caused by this change.)
