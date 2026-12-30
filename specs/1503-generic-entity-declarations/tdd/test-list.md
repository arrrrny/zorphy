---
feature: 1503-generic-entity-declarations
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1503: generic entity declarations (`class $Foo<T>`)

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a generic root entity emits `class $Box<T>` with its type parameter and a `T`-typed field | #1503 | unit | DONE | `zorphy/test/cli/generators/entity_template_generator_test.dart` |
| R2 | a generic union root declares `<T>` on the root and each variant and implements `$Shape<T>` | #1503 | unit | DONE | `zorphy/test/cli/generators/entity_template_generator_test.dart` |
| R3 | a generic subtype and an inline subtype of a generic sealed root inherit the parameter and implement `$Box<T>` / `$Shape<T>` | #1503 | unit | DONE | `zorphy/test/cli/generators/entity_template_generator_test.dart` |
| R4 | `zorphy create --type-param T` emits the generic declaration | #1503 | unit | DONE | `zorphy/test/cli/commands/entity_commands_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `EntityConfig.typeParams` is carried through the model and its mirrored test | #1503 | unit | DONE | `zorphy/test/cli/models/entity_config_test.dart` |
| N2 | the public API golden carries `EntityConfig.typeParams` and the regenerated `api.txt` matches | #1503 | unit | DONE | `zorphy/test/api/api_summary_golden_test.dart` |
