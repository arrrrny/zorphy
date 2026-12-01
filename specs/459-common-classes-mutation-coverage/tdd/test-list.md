# TDD Test List — 459: common/classes.dart mutation coverage

Feature: evaluate every mutant generated for `zorphy/lib/src/common/classes.dart`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | `Interface` normalizes generic names/bounds and preserves flags, fields, and wire value | `zorphy/test/runtime/classes_evaluated_test.dart` | DONE |
| 2 | `Interface` rejects mismatched generic lists | `zorphy/test/runtime/classes_evaluated_test.dart` | DONE |
| 3 | `Interface.fromGenerics` preserves prebuilt values and defaults | `zorphy/test/runtime/classes_evaluated_test.dart` | DONE |
| 4 | `InterfaceWithComment` normalizes nulls and preserves metadata/string form | `zorphy/test/runtime/classes_evaluated_test.dart` | DONE |
| 5 | `ClassDef`, `GenericsNameType`, and `MethodDetails` preserve descriptor values | `zorphy/test/runtime/classes_evaluated_test.dart` | DONE |
| 6 | Final format-aware sweep kills every generated mutant | `.dart_tool/common-classes-final/mutation-test.xunit.xml` | PENDING |
