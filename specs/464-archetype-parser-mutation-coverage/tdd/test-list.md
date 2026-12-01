# TDD Test List — 464: archetype_parser.dart mutation coverage

Feature: evaluate every mutant generated for
`zorphy/lib/src/parser/archetype_parser.dart` with analyzer-backed runtime
fixtures.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | All five archetypes parse their values and defaults | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 2 | Detection order, library immutability, and domain-bool checking are pinned | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 3 | Union variants and named variant factories preserve order and parameters | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 4 | Static methods and body factories preserve signatures and bodies | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 5 | Unnamed factories normalize analyzer `new` names to the IR empty name | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 6 | Variants with `fromTrusted` are omitted | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 7 | Member bodies cover block, expression, empty, abstract, and part-file cases | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 8 | Session and defensive parser branches fail closed | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` | COMPLETE |
| 9 | Final format-aware sweep kills every generated mutant | `.dart_tool/archetype-parser-final/mutation-test.xunit.xml` | COMPLETE |
