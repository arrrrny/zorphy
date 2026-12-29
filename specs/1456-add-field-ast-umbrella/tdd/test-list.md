---
feature: 1456-add-field-ast-umbrella
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1456: AST add-field, v3 scaffolding, mutation commands, data-driven umbrella

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | AST `add-field` inserts fields into the existing entity class and keeps imports valid | #1456 | unit | DONE | `zorphy/test/cli/entity_creator/field_helpers_test.dart`, `zorphy/test/cli/entity_creator_test.dart` |
| R2 | v3 flags (`archetype`, `extends`, `subtypes`, `variant`, `index`, `intent`) emit through the template generator | #1456 | unit | DONE | `zorphy/test/cli/generators/entity_template_generator_test.dart`, `zorphy/test/cli/commands/entity_commands_test.dart` |
| R3 | `removeField`, `addVariant` and `addIndex` rewrite the source structurally and preserve existing members | #1456 | unit | DONE | `zorphy/test/cli/entity_creator_test.dart`, `zorphy/test/cli/entity_creator/field_helpers_test.dart` |
| R4 | umbrella types are discovered data-driven from the installed package and `zorphy.umbrella` pubspec config | #1456 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart`, `zorphy/test/runtime/entity_creator_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | an umbrella type beyond the retired hardcoded list is discovered by scanning the package lib | #1456 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| N2 | an unmatched `$` type yields a typed failure rather than a mis-emitted import | #1456 | unit | DONE | `zorphy/test/runtime/entity_creator_test.dart` |
| N3 | malformed add commands return structured failures with stack traces | #1456 | unit | DONE | `zorphy/test/cli/typed_exception_handling_test.dart` |
