# TDD Cycle Log — 1040: value-object collection fields are snapshotted unmodifiable

Scope: `zorphy/lib/src/emission/polymorphic_class_emitter.dart` (the
`fromTrusted` collection snapshot), `zorphy/test/emission/polymorphic_class_emitter_test.dart`
(the contract).

A `@ZorphyValue` is documented as an immutable composition type, but its
collection fields were snapshotted with `Map<String, String>.of(headers)` /
`List<String>.of(tags)` / `Set<int>.of(codes)`. `.of` copies but the copy stays
MUTABLE, so `value.headers['x'] = 'y'` mutated an already-built value object
(zorphy#1040). The fix keeps the #284 defensive copy and makes it
UNMODIFIABLE (`.unmodifiable`) for the `value` archetype only; entity / state /
intent keep the mutable copy they had.

## Cycle 1 — RED: a value object's collection copy is mutable

`test/emission/polymorphic_class_emitter_test.dart` composes a real
`@ZorphyValue` with `Map`, `List`, `Set` and a NULLABLE `Map` field through the
whole pipeline, and asserts each initializer is `.unmodifiable` (the nullable
one null-guarded). A companion test pins the other direction: the same shape on
an `@ZorphyEntity` still emits the mutable `Map<String, String>.of(headers)`
(#284), so the change cannot silently widen.

**RED evidence (commands run, output excerpted):**

- `dart test -j 2 test/emission/polymorphic_class_emitter_test.dart` → `00:15 +12 -1: Some tests failed.`
  The entity test passes on the base; the value test is the one failure, for
  the issue's exact reason: the emitted initializer is `Map.of`, not an
  immutable copy.

```
$ dart test -j 2 test/emission/polymorphic_class_emitter_test.dart
  Expected: contains 'Map<String, String>.unmodifiable(headers)'
    Actual: 'final class _ZorphyCopyWithSentinel {\n'
              '  }) : headers = Map<String, String>.of(headers),\n'
00:15 +12 -1: Some tests failed.
Failing tests:
  test/emission/polymorphic_class_emitter_test.dart: zorphy#1040 — a value object snapshots collections unmodifiable Map/List/Set fields are copied unmodifiable, a nullable one stays null
```

## Cycle 2 — GREEN: the value snapshot is unmodifiable

`_collectionSnapshot` now takes the node: it resolves the bare collection type
once (`_collectionType`, still used by the const-ness/equality predicates) and
returns `<bare>.unmodifiable` for `ArchetypeKind.value`, `<bare>.of` otherwise.

- `dart test -j 2 test/emission/polymorphic_class_emitter_test.dart` → `00:14 +13: All tests passed!`

The touched-slice sweep also stayed green:

- `dart test -j 2 test/golden/ test/generation/collection_snapshot_equality_test.dart test/generation/type_parameter_equality_test.dart test/generation/issue_474_nullary_generic_hashcode_test.dart test/release/generated_amplification_guard_test.dart test/release/wire_capability_matrix_test.dart` → `00:31 +160: All tests passed!`
- `dart analyze lib/src/emission/polymorphic_class_emitter.dart test/emission/polymorphic_class_emitter_test.dart` → `No issues found!`
