---
feature: 1474-cli-repair
loop: outside-in
spec_criteria: 8
suite_baseline: green
---
# Test List — 1474: repair broken zorphy CLI commands (issue #1455)

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | item 1: `build --clean` runs `build_runner clean` as a separate process before build; watch does not pass `--delete-conflicting-outputs` | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart`, `zorphy/test/cli/commands/build_commands_test.dart` |
| R2 | item 2: the CLI invokes `zorphy` (not `zorphy_cli`); the version checker verifies by running `zorphy` | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart`, `zorphy/test/cli/services/version_checker_test.dart` |
| R3 | item 3: `from-json` nested objects emit as `@ZorphyValue()` with no phantom `principalKey` | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart` |
| R4 | item 4: `--extends`, `--subtypes` and `--generate-subs` propagate the right archetype and subtype wiring | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart`, `zorphy/test/cli/entity_creator_emission_test.dart` |
| R5 | item 5: the five first-class v3 wire types are primitives and emit the `dart:typed_data` import | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart` |
| R6 | item 6: `createEnum` no longer emits the dead `@JsonValue` annotation | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart`, `zorphy/test/cli/entity_creator_emission_test.dart` |
| R7 | item 7: `doctor --json` writes logs to stderr, leaving stdout pure JSON | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart` |
| R8 | item 8: dead `--filter`/`--package` flags are gone, scaffold headers carry no timestamp, and `migrate_v3 --version` reports the package version | #1455 | unit | DONE | `zorphy/test/cli/issue_1455_regression_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `shellExitCode` passes a normal code through and maps a signalled child to `128 + signal`; `BuildCommand`/`WatchCommand` forward exit codes | #1455 | unit | DONE | `zorphy/test/cli/commands/build_commands_test.dart` |
| N2 | `EntityCreator` emission emits sorted enum barrels, repeatable `@ZorphyIndex` annotations, composite principal keys and rejects bad identifiers | #1455 | unit | DONE | `zorphy/test/cli/entity_creator_emission_test.dart` |
| N3 | `VersionChecker` reports network/parse/timeout errors without crashing on a list or null JSON body | #1455 | unit | DONE | `zorphy/test/cli/services/version_checker_test.dart` |
