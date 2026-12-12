# TDD Test List — 1019: Zorphy emits `.zorphy.dart` exclusively

Feature: `zorphy` claimed BOTH `.zorphy.dart` and `.g.dart` in its builder
`build_extensions` (and disabled `source_gen|combining_builder` to keep that
claim uncontested), so a library that also runs json_serializable / riverpod /
freezed had two generators fighting over one `.g.dart` output. Zorphy now claims
`.zorphy.dart` only, scaffolds that part, and decides `.g.dart` ownership from
the AST during migration (Trap 11).

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `build.yaml` claims `.zorphy.dart` only — `build_extensions` carries zero `.g.dart` entries — and no longer disables `source_gen\|combining_builder` | `zorphy/test/emission/shared_part_builder_test.dart` | DONE |
| 2 | `zorphySharedPartBuilder` writes `.zorphy.dart` only, and its emitted source is formatted in the tall style | `zorphy/test/emission/shared_part_builder_test.dart`, `zorphy/test/emission/shared_part_builder_format_test.dart` | DONE |
| 3 | `zorphy create` scaffolds `part '<name>.zorphy.dart';`, never `.g.dart` | `zorphy/test/cli/generators/entity_template_generator_test.dart` | DONE |
| 4 | `project_validator` treats `.zorphy.dart` as the sole Zorphy generated part: a `.g.dart` part alone does not satisfy it, and the finding names `.zorphy.dart` only | `zorphy/test/runtime/project_validator_test.dart`, `zorphy/test/cli/services/project_validator_test.dart`, `zorphy/test/support/project_validator_test_suite.dart` | DONE |
| 5 | Codemod, pure-Zorphy file: a `.g.dart` part is rewritten to `.zorphy.dart` (including a CRLF trailing newline consumed as one unit) | `zorphy/test/migration/part_directive_cleaner_test.dart` | DONE |
| 6 | Codemod, coexistence: a Zorphy archetype in a file that also carries `@JsonSerializable` / `@riverpod` / `@freezed` / `@RealmModel` gets `.zorphy.dart` inserted and keeps `.g.dart` | `zorphy/test/migration/part_directive_cleaner_test.dart` | DONE |
| 7 | Codemod, non-Zorphy file: no Zorphy archetype means `.g.dart` is left untouched | `zorphy/test/migration/part_directive_cleaner_test.dart` | DONE |
| 8 | The v3 codemod end-to-end migration keeps every mandatory `.zorphy.dart` part and its report counts unchanged | `zorphy/test/migration/migrate_v3_test.dart`, `zorphy_migrator/test/report_test.dart` | DONE |
| 9 | A library declaring BOTH `@ZorphyValue` and `@JsonSerializable`, with both part directives, writes exactly one asset: `lib/nodes.zorphy.dart` | `zorphy/test/emission/shared_part_builder_test.dart` | DONE |
| 10 | `zorphy migrate_v3 --apply` over the 15-entity fixture keeps every `.zorphy.dart` part, `build_runner` regenerates them, and the migrated tree analyzes clean with `--fatal-infos` | `zorphy/test/migration/applied_multi_entity_migration_test.dart` | DONE |
| 11 | The CLI/MCP parity surface keeps its emitters working against the new part contract | `zorphy/test/cli/v3_cli_and_mcp_e2e_test.dart`, `zorphy/test/validate_test.dart` | DONE |

## Not covered by a test, and why

- The downstream `zuraffa` codegen that consumes the part (arrrrny/zuraffa#2433)
  is a cross-repo gate, not a unit test in this package.
- The hand-written `example/build.yaml` narrowing is configuration, exercised
  transitively by the example's own `build_runner` run in CI's `prepare` job.
