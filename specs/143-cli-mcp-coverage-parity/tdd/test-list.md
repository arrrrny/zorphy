# TDD Test List — 143: CLI/MCP coverage parity

Feature: close the CLI↔MCP coverage gap. Every in-scope CLI command gains an
MCP twin in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`; blocking (`watch`) and
machine-mutating (`self-update`) commands stay out (FR-007). Companion to
`specs/143-cli-mcp-coverage-parity/spec.md`; RED→GREEN record in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

| FR | Behavior | Test file | Status |
|----|----------|-----------|--------|
| FR-001 | Server exposes a tool for every in-scope CLI capability | `zorphy/test/cli/mcp_tool_catalog_test.dart` | DONE |
| FR-002 | Every advertised tool is exercised by ≥1 test | `zorphy/test/cli/mcp_tool_catalog_test.dart` | DONE |
| FR-003 | Each new tool produces the same observable outcome as its CLI twin | `zorphy/test/cli/mcp_parity_tools_test.dart` | DONE |
| FR-004 | Tool failures are reported in the result, naming the problem | `zorphy/test/cli/mcp_tools_test.dart` | DONE |
| FR-005 | Existing tool names/arguments keep working | `zorphy/test/cli/mcp_tools_test.dart` | DONE |
| FR-006 | Tests written red-first (RED record per behavior) | `specs/143-cli-mcp-coverage-parity/tdd/cycle-log.md` | DONE |
| FR-007 | `watch` / `self-update` stay out of the catalog | `zorphy/test/cli/mcp_tool_catalog_test.dart` | DONE |
| FR-008 | Tools, tests and spec land in one PR | this PR | DONE |

## Notes

- The parity suite drives the real server over stdio in a throwaway project
  (`zorphy/test/support/mcp_harness.dart`).
- The `build` parity test runs `build_runner` in the throwaway project and
  carries a 2-minute per-test timeout (build_runner exceeds the 30s default on
  a cold, loaded runner).