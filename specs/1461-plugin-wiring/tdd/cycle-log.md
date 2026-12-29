# TDD cycle-log — issue #1461 (option A: wire the plugin surface)

Feature: wire `ZorphyPlugin`/`PluginRegistry` into the production build
pipeline and replace the part-incompatible `extraLibraryDirectives` with
required-import validation/diagnostics.

Each behavior was driven red-first: the new test was written against the
intended API and run against the pre-change library (`origin/master`,
`5e1673c6`), failing to compile until the implementation landed. The RED
records below are that real output, captured in a throwaway worktree of the
pre-change commit with the new tests dropped in (`dart analyze` reports the
missing API as issues; the implementation lands the API and the analyze goes
clean).

## Behavior 1 — enrich `PluginContext`/`PluginField` from the IR

`principalKeyFields` (composite identity), and `PluginField.wireName`,
`isIgnored`, `isEnum`, `isRedacted`, `mockHint`, `typeParameters`.

**RED evidence (analyze-based, pre-fix):**

$ dart analyze test/plugin/plugin_context_enrichment_test.dart
88 issues found.

The new test does not compile against the pre-change library — the getters it
asserts (`principalKeyFields`, `wireName`, `isIgnored`, `isRedacted`, `isEnum`,
`mockHint`, `typeParameters`) do not exist yet. (`dart test` on the same file
fails to load with the same missing-getter errors.) Green after:
`dart test test/plugin/plugin_context_enrichment_test.dart` → `All tests passed!`
(7/7).

## Behavior 2 — wire the registry into `ArchetypeComposer` (transform routing)

A union root through `transformClass` then `transformUnionRoot`, patches
through `transformPatch`, descriptors through `transformDescriptor`, everything
else through `transformClass`; an empty registry is the identity
(byte-identical output, preserving the #386 acceptance).

**RED evidence (analyze-based, pre-fix):**

$ dart analyze test/plugin/composer_plugin_wiring_test.dart
45 issues found.

The new test does not compile against the pre-change library — the composer
has no `registry` constructor parameter (`No named parameter with the name
'registry'`). Green after: `dart test test/plugin/composer_plugin_wiring_test.dart`
→ `All tests passed!` (2/2: routing + empty identity).

## Behavior 3 — replace `extraLibraryDirectives` with required-import validation/diagnostics

`ZorphyPlugin.requiredImports` / `PluginRegistry.requiredImports` (replacing
`extraLibraryDirectives`), and the composer validating them against the owning
library's imports, emitting a diagnostic comment for any it cannot satisfy.

**RED evidence (analyze-based, pre-fix):**

$ dart analyze test/plugin/required_imports_test.dart
58 issues found.

The new test does not compile against the pre-change library — the
`requiredImports` method does not exist (`The method 'requiredImports' isn't
defined for the type 'PluginRegistry'`) and `PluginContext` lacks
`principalKeyFields`. Green after: `dart test test/plugin/required_imports_test.dart`
→ all pass (fold, missing→diagnostic, provided→clean, empty→clean).

## Behavior 4 — `zorphyBuilderWithPlugins` end-to-end through the real builder

The production builder with a plugin registry drives the real shared-part
build; the transform reaches the generated part; an empty registry equals
`zorphyBuilder`; non-empty options config is still rejected.

**RED evidence (analyze-based, pre-fix):**

$ dart analyze test/plugin/builder_with_plugins_test.dart
41 issues found.

The new test does not compile against the pre-change library —
`zorphyBuilderWithPlugins` does not exist (`Method not found`). Green after:
`dart test test/plugin/builder_with_plugins_test.dart` → `All tests passed!`
(3/3).

## Regression notes

- `zorphy/test/plugin/v3_plugin_pipeline_test.dart` (the pre-existing #386
  suite) is updated to the new `requiredImports` API and stays green (9/9),
  including the empty-registry identity and the fold-in-order guarantee.
- `dart analyze lib/` → `No issues found!` after the change.
- `dart test test/api/api_summary_golden_test.dart` → 3/3 (the regenerated
  `zorphy/api.txt` matches the tree and regeneration is a no-op).
- The full package suite is run once before the PR push (see the PR body for
  the summary line).
