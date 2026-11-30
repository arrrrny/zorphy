# TDD Test List — 461: plugin_context.dart mutation coverage

Feature: evaluate every mutant generated for `zorphy/lib/src/plugin/plugin_context.dart`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | `PluginField` preserves values and nullable string form | `zorphy/test/runtime/plugin_context_evaluated_test.dart` | DONE |
| 2 | `fromNode` maps every non-union archetype and preserves metadata | `zorphy/test/runtime/plugin_context_evaluated_test.dart` | DONE |
| 3 | Union roots and variants map to the union archetype with exact flags | `zorphy/test/runtime/plugin_context_evaluated_test.dart` | DONE |
| 4 | Non-union sealed nodes are neither union roots nor variants | `zorphy/test/runtime/plugin_context_evaluated_test.dart` | DONE |
| 4 | Field snapshots preserve order, type text, nullability, and immutability | `zorphy/test/runtime/plugin_context_evaluated_test.dart` | PENDING |
| 5 | `PluginContext.toString` preserves archetype and clean name | `zorphy/test/runtime/plugin_context_evaluated_test.dart` | PENDING |
| 6 | Final format-aware sweep kills every generated mutant | `.dart_tool/plugin-context-final/mutation-test.xunit.xml` | PENDING |
