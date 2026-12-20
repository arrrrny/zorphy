# TDD Test List — 1191: CLI hardening for issue #1200

Feature: the five findings of `arrrrny/zorphy#1200` are fixed and asserted.
The RED evidence for rows 1–2 lives in `tdd/cycle-log.md`; row 3's symptoms were
reproduced on `origin/master` and its behavior is pinned by process-level tests.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `_parseFields` tracks `<>`, `()`, `[]` and `{}` depth, parses record types, and reports unmatched delimiters | `zorphy/test/cli/utils/field_parser_test.dart` | DONE |
| 2 | `VersionChecker` compares with `pub_semver` (prerelease/build metadata) and sends `User-Agent: zorphy/$currentVersion` | `zorphy/test/cli/services/version_checker_test.dart` | DONE |
| 3 | CLI errors go to stderr with exit 2 for usage errors and 1 for runtime errors | `zorphy/test/cli/runner_test.dart` | DONE |
| 4 | `-v`/`--version` only applies at the top level, never to a subcommand or after `--` | `zorphy/test/cli/runner_test.dart` | DONE |
| 5 | Subcommands live in `lib/src/cli/commands/` behind a thin dispatcher | `zorphy/test/cli/commands/entity_commands_test.dart`, `build_commands_test.dart`, `inspect_commands_test.dart`, `update_commands_test.dart` | DONE |
| 6 | Signal forwarding still reaches the build child | `zorphy/test/cli/utils/signal_forwarding_test.dart` | DONE |
| 7 | The slice analyzes and formats clean | `dart analyze bin/zorphy_cli.dart lib/src/cli test/cli` | DONE |
| 8 | `VersionChecker` caps the HTTP body at 1 MiB and decodes invalid UTF-8 leniently | `zorphy/test/cli/services/version_checker_test.dart` | DONE |
| 9 | A non-object pub.dev JSON body is a parse failure, never a `TypeError` | `zorphy/test/cli/services/version_checker_test.dart` | DONE |
| 10 | Build metadata projects to its base precedence, with no empty pre string | `zorphy/test/cli/services/version_checker_test.dart` | DONE |
| 11 | CLI command results and errors go through injectable output sinks | `zorphy/test/cli/commands/entity_commands_test.dart`, `inspect_commands_test.dart`, `runner_test.dart` | DONE |
