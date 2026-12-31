# TDD Test List — 1557: MCP validate confines sourceDirs to the workspace root

Feature: `ZorphyMcpServer._validate` confines every `sourceDirs` entry to the
workspace root — absolute paths outside it, and symlinks that escape it, are
rejected without ever scanning them, while valid workspace-relative entries
still resolve (against the directory argument) and pass. RED evidence for each
cycle lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | An absolute `sourceDirs` outside the workspace is rejected and never scanned | `rejects an absolute sourceDirs outside the workspace and never scans it` | COMPLETE |
| 2 | A `sourceDirs` symlink that escapes the workspace is rejected | `rejects a sourceDirs symlink that escapes the workspace` | COMPLETE |
| 3 | Valid workspace-relative `sourceDirs` are still accepted (AC2) | `still accepts valid workspace-relative sourceDirs (AC2)` | COMPLETE |
| 4 | `sourceDirs` resolves against the directory argument (pins the confinement join) | `resolves sourceDirs against the directory argument (pins the confinement join)` | COMPLETE |
| 5 | `validate` renders each finding with its file path | `validate renders each finding with its file path` | COMPLETE |
| 6 | `validate` honors `sourceDirs` and renders line/fix metadata | `validate honors sourceDirs and renders line/fix metadata` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of the `_validate` guard.** The file is graded by the
  merge gate; this PR extends the confinement assertions, not its scope.