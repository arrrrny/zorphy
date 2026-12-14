# TDD Cycle Log — Issue #1027 (3.9.0 v2-residue cleanup)

Append-only evidence for the removals carried by `feat/issue-1027`:
`List_E`, `Opt`/`OptExtension`, the legacy `Patch<T>` entry point,
`MergeMode`, the smart-merge module, `ZorphyScalarKeyAccess`, and the
`json_annotation` dependency of `zorphy_annotation`.

The removing change is pinned by one evaluated regression,
`zorphy/test/release/v2_residue_absence_test.dart`: it asserts the sources are
gone, the barrels no longer export them, the two legacy declarations are gone
from their files, and layer 0 depends on `crypto` + `meta` only. It was written
before any deletion, so its failure is the RED record for the whole cleanup.

---

## Cycle 1 — RED: the absence gate fails on the 3.8.5 tree

**Test-first step.** `v2_residue_absence_test.dart` was added to the untouched
tree. Every group failed: all four removed paths still existed, the barrels
still exported the surface, `Patch<T>` / `ZorphyScalarKeyAccess` were still
declared, and `zorphy_annotation` still listed `json_annotation`.

**RED evidence** (command run, output excerpted):

- `cd zorphy && dart test -j 2 test/release/v2_residue_absence_test.dart` → `00:00 +0 -4: Some tests failed.`
  - `the removed sources no longer ship` → `Expected: empty` / `Actual: [...]` (non-empty)
  - `the barrels no longer export the removed surface` → a `src/List_E.dart` export was found
  - `the legacy Patch<T> and ZorphyScalarKeyAccess declarations are gone` → the `abstract class Patch<T>` block was found in `patch.dart`
  - `zorphy_annotation depends only on crypto and meta` →
    `Expected: Set:['crypto', 'meta']` / `Actual: Set:['crypto', 'json_annotation', 'meta']`

**GREEN step.** Deleted the three deprecated annotation sources and
`zorphy/lib/src/merge/`, removed the legacy `Patch<T>` and
`ZorphyScalarKeyAccess` declarations, dropped the `implements Patch<…>` clauses
and their `applyTo` legacy entry points (generated patch classes keep emitting
`applyTo` for their own callers), trimmed the barrel exports, and removed
`json_annotation` from `zorphy_annotation/pubspec.yaml`.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release/v2_residue_absence_test.dart`
  → `00:00 +4: All tests passed!`

---

## Cycle 2 — RED: the scaffold and migrator still emit `@JsonKey` after layer 0 stopped exporting it

**Test-first step.** Expectations were changed before the emitters were:
`entity_template_generator_test.dart` and `entity_creator_emission_test.dart`
now expect `@ZorphyField(wireName: …)` from a scaffolded wire-named field, and
`rewriter_test.dart` / `report_test.dart` exercise the migrator's
`json_annotation` import and its report step.

**RED evidence** (commands run, output excerpted):

- `cd zorphy && dart test -j 2 test/cli/generators/entity_template_generator_test.dart test/cli/entity_creator_emission_test.dart` → `00:01 +79 -3: Some tests failed.`
  - `escaping and determinism (#368) a JSON name with a quote, backslash and dollar escapes to valid Dart`
  - `escaping and determinism (#368) a JSON name with a newline escapes to a single-line literal`
  - `EntityCreator source emission addFields emits getters and preserves the surrounding source`
- `cd zorphy_migrator && dart test -j 2 test/rewriter_test.dart` → `00:00 +0 -1: Some tests failed.`
  - `Error: The method 'ensureJsonAnnotationImport' isn't defined for the type 'Rewriter'.`
- `cd zorphy_migrator && dart test -j 2 test/report_test.dart` → `Some tests failed.`
  - the three `MigrationReport.toMarkdown` next-steps expectations

**GREEN step.** `_addFields` emits `@ZorphyField(wireName: …)` (zorphy's own
annotation) instead of `@JsonKey(name: …)`; `Rewriter.ensureJsonAnnotationImport`
inserts the explicit `json_annotation` import when a migrated library keeps a
`@JsonKey`; the migration report's step 1 names that dependency; the lockstep
fixture types the scalar helpers on `ZorphySingleKeyDescriptor`.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/cli/generators/entity_template_generator_test.dart test/cli/entity_creator_emission_test.dart` → `00:01 +82: All tests passed!`
- `cd zorphy_migrator && dart test -j 2 test/report_test.dart test/rewriter_test.dart` → `00:00 +28: All tests passed!`
- `cd zorphy_migrator && dart test -j 2 test/smoke_e2e_test.dart` → `01:11 +1: All tests passed!`
- `bash scripts/check_lockstep_consumer.sh` → `OK: a fresh consumer resolves and compiles against zorphy_annotation`

## Rows 5-6 evidence (test-list.md)

- Row 5, `cd zorphy && dart test -j 2 test/runtime/patch_algebra_evaluated_test.dart test/runtime/patch_base_evaluated_test.dart` → `00:00 +52: All tests passed!`
- Row 5, `cd zorphy_annotation && dart test -j 2 test/patch_collections_test.dart test/zorphy_entity_descriptor_test.dart` → `00:00 +38: All tests passed!`
- Row 6, `bash scripts/check_version_sync.sh` → `OK: all 3 packages at version 3.9.0, with matching zorphy_annotation dependency constraints`
- Row 6, `cd zorphy && dart test -j 2 test/release/version_sync_test.dart` → `00:00 +11: All tests passed!`
