# Cycle Log — 1186: typed exception handlers instead of bare `catch` clauses

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-19. Issue: arrrrny/zorphy#1186.

---

## Cycle 1 — the static guard finds the 13 bare clauses, and each is typed

**Test-first step.** Wrote `zorphy/test/audit/no_bare_catch_audit_test.dart`
BEFORE touching any source: it parses every `.dart` file under
`zorphy/lib`, `zorphy_annotation/lib` and `zorphy_migrator/lib` with the
analyzer AST and reports every `CatchClause` whose `exceptionType` is null
(a structural scan, so a `catch (` in a comment or a string literal is not a
clause). The issue's grep guard is the same assertion, made comment-proof.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/audit/no_bare_catch_audit_test.dart`
  → `00:03 +0 -1: Some tests failed.`
  - the guard listed exactly the issue's 13 sites:
    `zorphy/lib/src/cli/entity_creator.dart:150`,
    `zorphy/lib/src/cli/entity_creator.dart:198`,
    `zorphy/lib/src/cli/entity_creator/creation_helpers.dart:138`,
    `zorphy/lib/src/cli/services/project_validator/checks_annotation.dart:13`,
    `zorphy/lib/src/cli/services/project_validator/checks_parts.dart:35`,
    `zorphy/lib/src/cli/services/version_checker.dart:105`,
    `zorphy/lib/src/cli/services/version_checker.dart:172`,
    `zorphy/lib/src/cli/services/version_checker.dart:204`,
    `zorphy/lib/src/cli/services/version_checker.dart:231`,
    `zorphy/lib/src/cli/services/version_checker.dart:282`,
    `zorphy/lib/src/mcp/zorphy_mcp_server.dart:131`,
    `zorphy/lib/src/mcp/zorphy_mcp_server/tool_dispatch.dart:34`,
    `zorphy_migrator/lib/src/cli.dart:106`

**GREEN step.** One handler per site, narrowed to what the `try` body can
actually throw and what the existing tests pin:

- `entity_creator.dart` (`createEnum`, `addFields`) and
  `entity_creator/creation_helpers.dart` (`_createImpl`):
  `on ArgumentError` + `on Exception` — the validation errors the CLI reports
  as a failure result stay results, while a VM `Error` from a generator bug now
  escapes instead of being swallowed.
- `checks_annotation.dart`, `checks_parts.dart`: `on ArgumentError` — the
  analyzer rejects unparseable source with `ArgumentError` (measured on
  analyzer 14: `Invalid argument(s): Content produced diagnostics when
  parsed`), and any other failure is a real error, not a parse rejection.
- `version_checker.dart` (5 sites): `on Object catch` at the result-returning
  boundary, next to the existing `on SocketException` / `on FormatException` /
  `on TimeoutException` / `on ProcessException` / `on TypeError` handlers; the
  paired tests pin that an injected `StateError` is reported as a result
  message, never thrown out of a CLI command.
- `mcp/zorphy_mcp_server.dart` (`_processLine`), `mcp/zorphy_mcp_server/
  tool_dispatch.dart` (`_callTool`): `on Object catch` at the JSON-RPC / MCP
  tool boundary, where any failure must become a protocol response or a text
  result instead of a dropped connection.
- `zorphy_migrator/lib/src/cli.dart` (`run`): `on Object catch` at the CLI
  boundary; the paired test pins that a detector `StateError` is an
  analysis-error exit, and the real detectors may throw analyzer errors.

**GREEN evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/audit/no_bare_catch_audit_test.dart
  test/runtime/entity_creator_test.dart test/cli/entity_creator_emission_test.dart
  test/cli/services/version_checker_test.dart
  test/cli/services/project_validator_test.dart
  test/mcp/zorphy_mcp_server/tool_dispatch_test.dart
  test/mcp/zorphy_mcp_server_test.dart`
  → `04:32 +272: All tests passed!`
- `cd zorphy_migrator && dart test -j 2 test/cli_test.dart`
  → `00:00 +13: All tests passed!`
- `dart analyze --fatal-infos lib` in each of the three packages
  → `No issues found!`

**Full verification (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2`
  → `25:24 +3530 -2: Some tests failed.` — both failures pre-exist on master
  and touch no file of this change:
  `test/release/module_size_test.dart` (`wire_stage_encode.dart` is 405 LOC,
  left by #1183) and `test/release/tdd_backfill_completeness_test.dart`
  (`specs/1182-patch-wire-type-outside-hierarchy` has no `tdd/test-list.md`).
- `cd zorphy_annotation && dart test -j 2` → `00:24 +272: All tests passed!`
- `cd zorphy_migrator && dart test -j 2` → `03:45 +181: All tests passed!`
- `dart analyze --fatal-infos` in `zorphy` (after the CI codegen steps),
  `zorphy_annotation` and `zorphy_migrator` → `No issues found!` (x3)
