# TDD Cycle Log — Issue #1763 (nested descriptor `Object?` cast)

Append-only evidence for the `zorphy/lib/src/emission/entity_descriptor_generator.dart`
change carried by `fix/issue-1763`. Mirrors the regression in
`zorphy/test/emission/entity_descriptor_generator_test.dart` (the paired test for
the changed source, AGENTS.md rule 9) and the sibling index writer
`zorphy/lib/src/emission/entity_descriptor_generator/indexes_class.dart`.

The defect: `_nestedChainSet` emitted `var inner = 'value as $leafType'`
unconditionally, so a nested leaf typed `Object?` got the redundant
`value as Object?` that `dart analyze --fatal-infos` rejects as
`unnecessary_cast` on the generated part (`entity.parent!.copyWith(customFields:
value as Object?)`). The earlier #1152 flat-field fix did not cover this nested
path. The fix routes the write through `helpers.narrowingCast`, which drops the
cast only for the nullable top type `Object?` and keeps it for `Object` and
ordinary narrowing types — the same policy the index writer already used.

---

## Cycle 1 — RED: the new regression test fails on the pre-fix emitter

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart`
  → `00:01 +10 -1: EntityDescriptorGenerator nested fieldByPath chains nested Object? leaf cast (#1763) a nested Object? leaf omits the redundant cast [E]`
  - `Expected: not contains 'valueasObject?'`
  - `Actual: ...(entity,value)=>entity.copyWith(parent:entity.parent.copyWith(customFields:valueasObject?),),...`

The pre-fix emitter widened the nested `/parent/customFields` write bridge to
`value as Object?`, which cannot narrow and is the `unnecessary_cast` the issue
reports on the generated part. The two control tests (non-nullable `Object` leaf
retains its cast; `String` leaf retains its narrowing cast) pass pre-fix, pinning
that the fixture exercises the real path and not a mask.

## Cycle 2 — GREEN: the fix routes the write through `narrowingCast`

**Fix.** `zorphy/lib/src/emission/entity_descriptor_generator.dart` —
`_nestedChainSet` now emits `helpers.narrowingCast('value', leafType)` instead of
`'value as $leafType'`, matching the parallel index writer
(`indexes_class.dart:254`).

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/entity_descriptor_generator_test.dart`
  → `00:01 +14: All tests passed!`