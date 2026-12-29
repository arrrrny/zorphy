---
feature: 1461-plugin-wiring
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1461: wire `ZorphyPlugin`/`PluginRegistry` + required-import validation

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `PluginContext`/`PluginField` carry the IR facets (`principalKeyFields`, `wireName`, `isIgnored`, `isEnum`, `isRedacted`, `mockHint`, `typeParameters`) | #1461 | unit | DONE | `zorphy/test/plugin/plugin_context_enrichment_test.dart` |
| R2 | `ArchetypeComposer` routes each emitted class through the registry's typed hooks and an empty registry is the identity | #1461 | unit | DONE | `zorphy/test/plugin/composer_plugin_wiring_test.dart`, `zorphy/test/plugin/v3_plugin_pipeline_test.dart` |
| R3 | `requiredImports` replaces `extraLibraryDirectives`; an unsatisfied import becomes a diagnostic comment | #1461 | unit | DONE | `zorphy/test/plugin/required_imports_test.dart`, `zorphy/test/plugin/v3_plugin_pipeline_test.dart` |
| R4 | `zorphyBuilderWithPlugins` drives the real builder end-to-end and still rejects non-empty options config | #1461 | integration | DONE | `zorphy/test/plugin/builder_with_plugins_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | plugin hook defaults are the identity and contribute no required imports | #1461 | unit | DONE | `zorphy/test/runtime/zorphy_plugin_evaluated_test.dart` |
| N2 | the registry folds every transform hook in plugin order | #1461 | unit | DONE | `zorphy/test/runtime/zorphy_plugin_evaluated_test.dart`, `zorphy/test/plugin/v3_plugin_pipeline_test.dart` |
