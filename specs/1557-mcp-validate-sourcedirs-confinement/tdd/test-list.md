# TDD Test List — 1557: MCP validate confines sourceDirs to the workspace root

Feature: `ZorphyMcpServer` `_validate` accepted `sourceDirs` pointing outside the
workspace root — a confinement hole in the MCP tool surface (#1557). The fix
confines validated source dirs to the workspace root.

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `_validate` rejects a `sourceDirs` entry outside the workspace root | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | DONE |
| 2 | `_validate` accepts in-root source dirs and still returns a valid config | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | DONE |

## Not covered by a test, and why

- None — the confinement behavior is asserted by the paired regression suite.