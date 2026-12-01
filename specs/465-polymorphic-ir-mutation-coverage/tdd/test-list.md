# TDD Test List — 465: polymorphic_ir.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy/lib/src/parser/polymorphic_ir.dart` with direct runtime tests.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Archetype and diagnostic enums preserve stable order and names | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 2 | Every diagnostic code renders its stable wire name and message | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 3 | Field IR defaults, nullability, bool detection, and metadata are pinned | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 4 | Variant factory, user member, and parameter records preserve their contracts | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 5 | Node IR defaults and string form are pinned | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 6 | `copyWith` preserves, replaces, clears (principalKey/replaySafe), keeps on null (root), and accepts false values correctly | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 7 | Graph empty/error state and root/node lookup paths are pinned | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | COMPLETE |
| 8 | Final format-aware sweep kills every generated mutant | `.dart_tool/polymorphic-ir-final/mutation-test.xunit.xml` | COMPLETE |
