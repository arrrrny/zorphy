# TDD Test List — 538: migrate_v3 must keep the mandatory `*.zorphy.dart` part directive

Feature: correct `zorphy/lib/src/migration/part_directive_cleaner.dart` so
migration keeps a correctly-named `part '<library>.zorphy.dart';` directive (the
mandatory v3 shared part), replaces a stale differently-named one with the
correct name (reporting the stale URI so `--apply` deletes it), and never strips
blind when the library name is unknown. `PartDirectiveCleanResult` gains
`restoredZorphyPart`. Companion to
`specs/538-migrate-v3-keep-zorphy-part/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A correctly-named `part 'product.zorphy.dart';` directive survives migration | `zorphy/test/migration/migrate_v3_test.dart` | DONE |
| 2 | A stale differently-named `*.zorphy.dart` directive is replaced with the correct name and reported via `restoredZorphyPart` | `zorphy/test/migration/migrate_v3_test.dart` | DONE |
| 3 | A directive is left untouched when the library name is unknown (never strip blind) | `zorphy/test/migration/migrate_v3_test.dart` | DONE |
| 4 | The migrated multi-entity corpus keeps its zorphy part and analyzes clean end to end | `zorphy/test/migration/applied_multi_entity_migration_test.dart` | DONE |

## Notes

- The RED is the `part 'product.zorphy.dart';` assertion against the base
  (unfixed) cleaner, which strips the directive.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.