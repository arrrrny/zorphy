# TDD Test List — 458: declared_type_text.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy/lib/src/parser/declared_type_text.dart` with real analyzer-resolved
fragments.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Valid field, getter, and constructor parameter types use display text | `zorphy/test/runtime/declared_type_text_evaluated_test.dart` | DONE |
| 2 | Nested invalid type arguments recover declared source text | `zorphy/test/runtime/declared_type_text_evaluated_test.dart` | DONE |
| 3 | Class fields, getters, and constructor parameters recover source | `zorphy/test/runtime/declared_type_text_evaluated_test.dart` | DONE |
| 4 | Mixin, extension, and enum fields/getters recover source | `zorphy/test/runtime/declared_type_text_evaluated_test.dart` | DONE |
| 5 | Abstract getter declarations recover their return type | `zorphy/test/runtime/declared_type_text_evaluated_test.dart` | DONE |
| 5 | Final format-aware sweep kills every generated mutant | `.dart_tool/declared-type-text-final-simplified/mutation-test.xunit.xml` | DONE |
