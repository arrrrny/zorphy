# TDD Test List — 463: cross_entity_import_detector.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy/lib/src/analysis/cross_entity_import_detector.dart` with spawn-free source
fixtures.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Empty and non-Zorphy sources return an empty result | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 2 | Self references are excluded in abstract and concrete forms | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 3 | Nullable, final, generic, map, and duplicate sibling references are detected | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 4 | Canonical and caller-supplied imports satisfy detection | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 5 | Guidance comments preserve the exact stable header and import lines | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 6 | Import scanning handles quotes, comments, strings, escapes, boundaries, and malformed input | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 7 | Snake-case conversion preserves acronym and digit behavior | `zorphy/test/runtime/cross_entity_import_detector_evaluated_test.dart` | COMPLETE |
| 8 | Final format-aware sweep kills every generated mutant | `.dart_tool/cross-entity-imports-final-2/mutation-test.xunit.xml` | COMPLETE |
