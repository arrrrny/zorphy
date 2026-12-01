# TDD Test List — 454: zorphy_field.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy_annotation/lib/src/zorphy_field.dart` in the spawn-free runtime suite.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Constructor metadata and get/set accessors preserve field identity | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 2 | `asObject` preserves metadata/read/write behavior and rejects mistyped writes | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 3 | `lens` bridges pointer, get, and immutable set behavior | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 4 | Equality, inequality, membership, null, and presence factories evaluate correctly | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 5 | Comparable and string extensions preserve operators and case sensitivity | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 6 | Ascending/descending sorts retain the field and compare correctly | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 7 | Nested predicates evaluate scalar, iterable, and null values | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 8 | Pointer registry returns the first exact match or null | `zorphy/test/runtime/zorphy_field_evaluated_test.dart` | DONE |
| 9 | Final format-aware sweep kills every generated mutant | `.dart_tool/zorphy-field-final/mutation-test.xunit.xml` | DONE |
