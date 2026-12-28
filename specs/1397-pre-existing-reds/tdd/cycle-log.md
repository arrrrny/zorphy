# TDD cycle log — PRISTINE BASE GREEN repair (task 0c800ab3)

Base-repair lane for `arrrrny/zorphy` (branch `fix/backfill-1397`). Restores
the pre-existing reds that blocked PR #1395's merge without touching #1395
itself. Records the RED evidence for the `zorphy/lib` behaviors this PR adds
or changes.

## 1. `lib/src/emission/mock_fixture_emitter/collection_seeds.dart` — empty-leaves guard in `_samplePatch` (was an uncaught crash)

Before: a generic dispatch child under a non-generic root emitted a mock
fixture that crashed with an uncaught `StateError` — `_samplePatch` called
`leaves.first` on the empty leaf list. After: the empty-leaves case emits the
`_unsupported` spec, mirroring the existing `isForeignBase` guard, so the
archetype composer emits instead of crashing.

**RED evidence (test failure):**

Command, run on the pre-fix tree (guard reverted):

```
dart test test/golden/archetype_composer_golden_test.dart
```

Output:

```
→ 00:00 +8 -1: Some tests failed.

Failing tests:
  test/golden/archetype_composer_golden_test.dart: ArchetypeComposer — review findings on #226 a generic dispatch child under a non-generic root still satisfies toWire on its concrete leaves

  Bad state: No element
  dart:core                                 List.first
  package:zorphy/src/emission/mock_fixture_emitter/collection_seeds.dart 90:60  _MockCollectionSeeds._samplePatch.<fn>
  package:code_builder/src/specs/method.g.dart 310:33                  _$MethodBuilder.update
  ...
  package:zorphy/src/emission/archetype_composer.dart 218:7             ArchetypeComposer.compose
  test/golden/archetype_composer_golden_test.dart 232:49                main.<fn>.<fn>
```

After restoring the guard: `dart test test/golden/archetype_composer_golden_test.dart` passes 12/12, and
`dart test test/release/module_size_test.dart` stays green.

## 2. `lib/src/shared_part_builder/builder_core.dart` — named caught types in bare catches (lint fix, behavior-preserving)

Three bare `catch (_)` clauses were replaced with `on Object catch (_)`.
Behavior-preserving: a bare catch and `on Object` both catch every thrown
object; the audit lint forbids the bare form. No behavior change is asserted
beyond the lint rule; `test/audit/no_bare_catch_audit_test.dart` passes 1/1
after the change.

## 3. Module splits (#1026 ceiling, no behavior change)

`class_value_members.dart` (368 → 335 LOC) and
`boundary_codec_emitter/emit_stage.dart` (358 → 346 LOC) were decomposed to
the 350-LOC module ceiling by moving leaf-classification helpers into
`class_misc_helpers.dart` and the `_foreignBaseStub` helper into
`private_helpers.dart` (same-library parts; private helpers, no public API
change). Emitted output is unchanged; the paired emitter and golden tests pass
and `module_size_test` is green. No RED record is owed for a pure move with no
behavior change.