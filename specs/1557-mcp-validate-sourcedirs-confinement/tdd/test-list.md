---
feature: 1557-mcp-validate-sourcedirs-confinement
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1557: MCP validate confines `sourceDirs` to the workspace root

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `validate` rejects an absolute `sourceDirs` outside the workspace, a `../` traversal that escapes it, and a symlink that escapes it, without scanning the outside tree; it resolves relative entries against the `directory` argument | #1557 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
| R2 | valid workspace-relative `sourceDirs` are still accepted (AC2 control) | #1557 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | every `effectiveSourceDirs` entry is confined via `confineWorkspacePath(p.join(directory, dir), argument: 'sourceDirs')` before `ProjectValidator` runs | #1557 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
