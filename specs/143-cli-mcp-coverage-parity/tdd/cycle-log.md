# TDD Cycle Log — 143: CLI/MCP coverage parity

Append-only evidence. Companion to `specs/143-cli-mcp-coverage-parity/tasks.md`.
The feature closes the CLI↔MCP coverage gap: every in-scope CLI command gains an
MCP twin in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`, with the parity and
tool-catalog suites driving the real server over stdio.

---

## Cycle 1 — parity + tool-catalog suites fail against the pre-feature server

**Test-first step.** The suites `zorphy/test/cli/mcp_parity_tools_test.dart` and
`zorphy/test/cli/mcp_tool_catalog_test.dart` (plus the `mcp_harness.dart` stdio
harness) were added before the server gained the new tools.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test test/cli/mcp_parity_tools_test.dart test/cli/mcp_tool_catalog_test.dart`
  → `01:52 +2 -7: Some tests failed` against the pre-feature `zorphy_mcp_server.dart` (merge-base `4790dc5`); excerpt:
  - `validate (CLI: validate) … Expected: contains 'broken' Actual:
    'error: invalid argument(s): unknown tool: validate'`
  - `doctor (CLI: doctor) … Actual: 'Error: Invalid argument(s): Unknown tool:
    doctor'`
  - failing set: `build`, `create_entity_from_json`, `doctor`, `new_entity`,
    `validate`, `... and 3 more`.

**GREEN step.** Implemented the missing tools/dispatch in
`zorphy/lib/src/mcp/zorphy_mcp_server.dart` (`validate`, `doctor`, `build`,
`new_entity`, `create_entity_from_json`, and the remaining parity twins), each
routing to the same implementation the CLI command uses.

**GREEN evidence.**

- `cd zorphy && dart test test/cli/mcp_parity_tools_test.dart test/cli/mcp_tool_catalog_test.dart`
  → all green (`+N -0`), the unknown-tool failures gone.
- `dart format --output=none --set-exit-if-changed .` clean at the fixed point.