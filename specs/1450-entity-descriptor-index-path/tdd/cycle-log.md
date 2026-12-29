# TDD Cycle Log — 1450: EntityDescriptor pointer/conflict/wire fixes + @ZorphyIndex.path resolution

Scope (this PR):
- `zorphy/lib/src/emission/entity_descriptor_generator.dart` (facade: `conflictingPaths`/`fieldByPath` delegation, the tokenized `_descriptorByPointer` + `_descriptorAllFields`/`_descriptorPointers`/`_descriptorWirePointers` lookup, closure-form field entries, mapped generated types)
- `zorphy/lib/src/emission/entity_descriptor_generator/sections_a.dart` (`conflictingPaths` delegates to `ZorphyPatchAlgebra`, `fieldByPath` routes through the resolver, `migrateWire` bound-name/null — no unbound bare identifier)
- `zorphy/lib/src/emission/entity_descriptor_generator/indexes_class.dart` (nested index on a computed-getter root emits a valid setter; index component emits the field wire name)
- `zorphy/lib/src/parser/hierarchy_resolver/resolve_phases.dart` (rejects a sealed non-copyable intermediate; per-index segment resolution)
- `zorphy/lib/src/parser/hierarchy_resolver/resolve_finalize.dart` (`_fieldType`/`_instanceFieldType` walk `allSupertypes` so inherited fields resolve in dotted index paths)

Tests (mirrored pairs, updated/added):
- `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart`
- `zorphy/test/emission/entity_descriptor_generator/indexes_class_test.dart`
- `zorphy/test/parser/hierarchy_resolver_test.dart`
- `zorphy/test/runtime/entity_descriptor_generator_test.dart`
- `zorphy/test/emission/entity_descriptor_test.dart` (E2E, builds the example via build_runner)

The bug classes: (1) `EntityDescriptor.conflictingPaths` did not delegate to the patch algebra; (2) `fieldByPath` did not tokenize/honor wire names/nested pointers; (3) the emitter could emit an unbound bare `migrateWire` identifier; (4a) a nested `@ZorphyIndex.path` on a computed-getter root emitted an invalid `{ entity }` setter; (4c) the resolver did not reject a sealed non-copyable intermediate (emitted a `.copyWith` write that cannot rebuild); (4d) the resolver did not walk `allSupertypes`, so inherited fields in dotted index paths failed to resolve.

## Cycle 1 — RED: the generated descriptor did not compile (named-arg Field, record entries, unbound `$CartIntent` cast)

The E2E builds the real example via build_runner and analyzes/compiles the generated part. Before the lookup was rebuilt as parallel typed lists with closure-form field entries and mapped generated types, the generated descriptor did not compile:

```
$ dart test -j 2 test/emission/entity_descriptor_test.dart
  Expected: <0>
    Actual: <3>
  generated part does not compile:
    error - generated.dart:10969:101 - 1 positional argument expected by 'Field.new', but 0 found. - not_enough_positional_arguments
    error - generated.dart:10969:101 - The named parameter 'name' isn't defined. - undefined_named_parameter
    ... (jsonKey/pointer/get/set named params, entry.pointer/entry.field record access) ...
    error - generated.dart:11865:60 - The name '$CartIntent' isn't a type, so it can't be used in an 'as' expression. - cast_to_non_type
00:04 +1 -2: Some tests failed.
```

Root causes: the lookup entry type was a named-field record that `referType` mis-parsed (emitting garbled `List<({Field<...>> ...`), the field entries passed bare expressions where `Field.get/set` are closures, and the write bridge used the raw IR type (`$CartIntent`, non-nullable) instead of the mapped generated type (`CartIntent?`). All three are fixed by the parallel-list lookup, closure-form entries, and `concreteTypeName`-mapped cast types.

**RED evidence (commands run, output excerpted):**

- `dart test -j 2 test/emission/entity_descriptor_test.dart` → `00:04 +1 -2: Some tests failed.` with the `generated part does not compile` errors above (named-arg `Field.new`, record access, `$CartIntent` cast).

## Cycle 2 — RED: the runtime class-skeleton test saw unparseable generated output

Before the generated entry/type fixes, the emitted descriptor class was not parseable by dart_style (a stray quote/`}` in an entry string, a missing `.` in `trimmed.split('/')`, a missing `;` in `conflictingPaths`), so the whole class printed on one line with no comma spaces and the skeleton assertion failed:

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart --plain-name "the class skeleton is a final private-const holder"
  Expected: contains 'final class _ProductDescriptor implements A, B, C, D {'
    Actual: '...implements A,B,C,D {const _ProductDescriptor._(); ...'   (unformatted; dart_style bailed on the syntax error)
00:00 +0 -1: Some tests failed.
```

Fixed by emitting well-formed entries (`List<Field<...>>` + parallel pointer lists, closure get/set, mapped types) and correcting the generated bodies (`trimmed.split('/')`, `return a.conflictingPaths(b);`).

**RED evidence (commands run, output excerpted):**

- `dart test -j 2 test/runtime/entity_descriptor_generator_test.dart` → `00:00 +0 -1: Some tests failed.` (class-skeleton assertion; unformatted/malformed generated header).

## Cycle 3 — GREEN: descriptor emission, resolver, and E2E all green

After the fixes, the same suite compiles and passes:

```
$ dart test -j 2 test/emission/entity_descriptor_generator/sections_a_test.dart \
      test/emission/entity_descriptor_generator/indexes_class_test.dart \
      test/parser/hierarchy_resolver_test.dart \
      test/runtime/entity_descriptor_generator_test.dart \
      test/emission/entity_descriptor_test.dart
00:39 +72: All tests passed!
```

Plus a clean `dart analyze lib` (`No issues found`) and `dart format --set-exit-if-changed` on the touched files (clean).
---

## Cycle 4 — RED→GREEN: nested `fieldByPath` pointer emitted dotted, not RFC 6901 slash (PR #1509 fixes round)

The review (zuraffa-review[bot], PR #1509) found the nested descriptor pointer built dotted (`/a.b.c`) while the doc, the index emitter and the public contract use slash RFC 6901 (`/a/b/c`), so a nested slash pointer missed and only the dotted/wire alias resolved.

**RED evidence (commands run, output excerpted):**

- `dart test test/runtime/entity_descriptor_generator_test.dart --plain-name "nested fieldByPath slash pointer resolves"` (new regression test: builds a tiny build_runner fixture, runs a probe, asserts `Order.descriptor.fieldByPath('/shipping/city')` resolves):
```
01:40 +0 -1: a nested fieldByPath slash pointer resolves (PR #1509 review) [E]
  Expected: <0>
    Actual: <1>
  nested pointer resolution failed:
  FAIL: fieldByPath(/shipping/city) returned null
...
package:matcher  expect
test/runtime/entity_descriptor_generator_test.dart 840:5  main.<fn>
...
00:01 +0 -1: Some tests failed.
```
Before the fix the nested leaf is emitted with the dotted pointer `/shipping.city`, so the slash lookup misses.

Fix: emit the Dart pointer slash-separated (`final pointer = '/${path.split('.').join('/')}';` in `zorphy/lib/src/emission/entity_descriptor_generator.dart`) and correct the swapped doc labels; the regression test asserts both the Dart-name slash pointer (`/shipping/city`) and the wire-name slash pointer (`/shipWire/city`) resolve to the nested leaf.

**GREEN evidence (same test after the fix):**
```
$ dart test test/runtime/entity_descriptor_generator_test.dart -j 2
01:30 +29: All tests passed!
```
Plus the review-named suites green: `test/emission/entity_descriptor_generator/sections_a_test.dart` + `indexes_class_test.dart` (20 passed) and `test/parser/hierarchy_resolver_test.dart` (26 passed).
---

## Cycle 5 — RED→GREEN: nested descriptor getter unguarded for nullable parents (downstream_compat regression)

The #1450 emitter added `_descriptorAllFields`, but its getter closure for a
nested field under a nullable parent (e.g. `OutboxEntry.checkpoint.id`) was
emitted unguarded (`(entity) => entity.checkpoint.id`) while the setter
(`_nestedChainSet`) guarded the nullable intermediate. The unguarded getter
produced `unchecked_use_of_nullable_value` errors in the generated
`zuraffa_shapes.zorphy.dart` (id/label/recordedAt), failing the
`downstream_compat` gate (candidate zorphy 3.11.8 emitter smoke vs published
zuraffa_core 8.0.0-dev.70). Pristine master 9570c686 passes the same gate, so
the regression is the PR's emitter, not the base.

**RED evidence (pre-fix, merge result):**

```
$ bash scripts/check_downstream_compat.sh     # candidate zorphy 3.11.8 emitter smoke
  error - zuraffa_shapes.zorphy.dart:3752:37 - The property 'id' can't be unconditionally
          accessed because the receiver can be 'null'. - unchecked_use_of_nullable_value
  error - zuraffa_shapes.zorphy.dart:3761:37 - ... 'label' ... - unchecked_use_of_nullable_value
  error - zuraffa_shapes.zorphy.dart:3770:37 - ... 'recordedAt' ... - unchecked_use_of_nullable_value
  3 issues found.
check_downstream_compat: the part emitted by candidate zorphy 3.11.8 does not analyze clean under --fatal-infos
GATE VERDICT: red
```

Fix: `_nestedChainGet` now takes the segment list and mirrors the setter's
nullable-intermediate guards, returning `null` when a parent is null
(`(entity) => (entity.checkpoint != null) ? entity.checkpoint!.id : null`);
no `?` on non-nullable segments (avoids `unnecessary_question_mark`,
AGENTS.md rule 2).

**GREEN evidence (post-fix):** the merge gate re-runs `downstream_compat` on the
fixed merge result and it passes (no `unchecked_use_of_nullable_value`), with
`tdd_artifact_gate` and `test_pairing_gate` green.
