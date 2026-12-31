# TDD Test List — 1557: MCP validate confines sourceDirs to the workspace root

Feature: `ZorphyMcpServer._validate` confines `sourceDirs` to the workspace root,
rejecting escapes (#1557).

Backfilled from `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A `sourceDirs` entry outside the workspace root is rejected by `_validate` | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | DONE |
| 2 | In-workspace `sourceDirs` still validate and are accepted | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the RED confinement cycles on the
unfixed tree.

## Verification commands

- Single test: `dart test -n "<name>" <file>` (from `zorphy`)