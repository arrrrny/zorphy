---
feature: 1557-mcp-validate-sourcedirs-confinement
branch: fix/issue-1557
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
planned_at: 09c06640
updated_at: 09c06640
suite_baseline: green
---
# Test List — 1557: MCP validate confines sourceDirs to the workspace root

Backfilled from `tdd/cycle-log.md` (issue #1557). The regression tests were
written first and run against the unfixed tree (`4bb94211`, the fork point of
`fix/issue-1557`); the fix confines every `effectiveSourceDirs` entry with
`confineWorkspacePath` before the scanner runs. Every row is credited `DONE`
only against a test file that exists and passes on the fix.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | `validate` rejects an absolute `sourceDirs` outside the workspace and never scans it | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
| 2 | `validate` rejects a `../` traversal in `sourceDirs` that escapes the workspace | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
| 3 | `validate` rejects a `sourceDirs` symlink that escapes the workspace | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
| 4 | `validate` resolves `sourceDirs` against the directory argument (pins the confinement join) | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |

## Evidence

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart` → 4 red on the base (`00:33 +16 -4`), 20 passed on the fix (`00:33 +20: All tests passed!`).
- The AC2 control (`still accepts valid workspace-relative sourceDirs`) passes on both trees — the confinement does not break valid relative dirs.