---
feature: 1453-diagnostic-code-collisions
loop: outside-in
spec_criteria: 5
suite_baseline: green
---
# Test List — 1453: diagnostic code collisions + the PR #1475 review fixes

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a `@ZorphyEntity` subtype no longer reports a false E001; the required `principalKey` check applies to entity roots only | #1453 | unit | DONE | `zorphy/test/validator_test.dart`, `zorphy/test/validator_parity_test.dart` |
| R2 | a composite `principalKey` may have nullable components while a scalar key stays non-nullable | #1453 | unit | DONE | `zorphy/test/validator_test.dart`, `zorphy/test/validator_parity_test.dart` |
| R3 | constant-reference and inferred-typed `principalKey` members defer to the resolver instead of reporting invalid | #1453 | unit | DONE | `zorphy/test/validator_test.dart` |
| R4 | `hasCanonicalJsonForm` rejects `Iterable` while keeping `List<DateTime>` allowed | #1453 | unit | DONE | `zorphy/test/canonical_json_test.dart` |
| R5 | the two legacy CLI warnings use registry codes `ZORPHY_W007` / `ZORPHY_W009` instead of E007/E009 | #1453 | unit | DONE | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart`, `zorphy/test/validator_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | validator parity between the resolver and validator on the principalKey checks | #1453 | unit | DONE | `zorphy/test/validator_parity_test.dart` |
| N2 | the project-validator pubspec/indexes/parts checks and helpers stay green after the warning-code split | #1453 | unit | DONE | `zorphy/test/cli/services/project_validator/checks_pubspec_test.dart`, `zorphy/test/cli/services/project_validator/checks_indexes_helpers_test.dart`, `zorphy/test/cli/services/project_validator/checks_parts_test.dart` |
