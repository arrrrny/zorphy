# TDD Test List — 462: zorphy_plugin.dart mutation coverage

Feature: evaluate every mutant generated for `zorphy/lib/src/plugin/zorphy_plugin.dart`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Every plugin hook defaults to identity and no directives | `zorphy/test/runtime/zorphy_plugin_evaluated_test.dart` | DONE |
| 2 | An empty registry is the identity at every seam | `zorphy/test/runtime/zorphy_plugin_evaluated_test.dart` | DONE |
| 3 | Every transform hook folds plugins in order | `zorphy/test/runtime/zorphy_plugin_evaluated_test.dart` | DONE |
| 4 | Extra directives concatenate in plugin order | `zorphy/test/runtime/zorphy_plugin_evaluated_test.dart` | DONE |
| 5 | Final format-aware sweep kills every generated mutant | `.dart_tool/zorphy-plugin-final/mutation-test.xunit.xml` | PENDING |
