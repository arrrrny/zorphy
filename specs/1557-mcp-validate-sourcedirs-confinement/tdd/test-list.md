# TDD Test List — 1557: MCP validate confines sourceDirs to the workspace root

Feature: `zorphy/lib/src/mcp/zorphy_mcp_server/more_tools.dart` (`_validate`)
confines every effective `sourceDirs` entry to the workspace root before the
scanner runs, so absolute escapes, `../` traversal, and symlink escapes are
rejected instead of scanned. RED evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | An absolute `sourceDirs` outside the workspace is rejected and never scanned | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | COMPLETE |
| 2 | A `../` traversal in `sourceDirs` that escapes the workspace is rejected | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | COMPLETE |
| 3 | A `sourceDirs` symlink that escapes the workspace is rejected | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | COMPLETE |
| 4 | `sourceDirs` resolves against the directory argument (pins the confinement join) | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | COMPLETE |
| 5 | Valid workspace-relative `sourceDirs` still pass (AC2 control) | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: the four confinement tests were RED on the unfixed
tree (base `4bb94211`) and GREEN after confining each `effectiveSourceDirs`
entry with `confineWorkspacePath` before the scanner runs.

## Not in this PR (named, not silently dropped)

- Full-suite run — deferred to the merge gate (forklift#1184); the cycle-log
  records the sliced run plus `dart analyze --fatal-warnings` clean.