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
---

## Cycle 2 — the in-process MCP suite selects its workspace without a process-wide chdir (PR #1270 review)

**Test-first step.** The in-process suite pointed the MCP tools at its scratch
project by assigning `Directory.current` in `setUp` and restoring it in
`tearDown`. `Directory.current` is process state: at `-j 2` the suites share a
pid, so the change is visible to every other isolate (the coverage ratchet reads
`coverage-floor.txt` relatively and the stdio harness caches
`Directory.current.path`). The suite was changed FIRST to set an injectable
`server.workspaceRootOverride` instead:

```dart
setUp(() async {
  workdir = await Directory.systemTemp.createTemp('zorphy_mcp_inproc_');
  server.workspaceRootOverride = workdir.path;
});

tearDown(() async {
  server.workspaceRootOverride = null;
  await workdir.delete(recursive: true);
});
```

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart` → `+0 -1: Some tests failed.`
  - `Failed to load "test/mcp/zorphy_mcp_server_in_process_test.dart":`
  - `Error: Setter not found: 'workspaceRootOverride'.` (lines 30 and 34)

**GREEN step.** `zorphy/lib/src/mcp/zorphy_mcp_server/entity_tools.dart`: added
the `@visibleForTesting String? workspaceRootOverride;` and made
`_workspaceRoot` read `workspaceRootOverride ?? Directory.current.path`. The
override is isolate-local (top-level variables are not shared between
isolates), so it cannot race another suite. `more_tools.dart`: `_build` passes
`workingDirectory: _workspaceRoot` to `runProcessCapturingOutput`, so the
spawned `build_runner` runs in the selected workspace instead of inheriting the
process cwd.

**GREEN evidence (commands run):**

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart` → `+6: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart test/release/coverage_floor_ratchet_test.dart test/mcp/zorphy_mcp_server/entity_tools_test.dart` → `+21: All tests passed!` (the two racing suites run together)
- `cd zorphy && dart test -j 2 test/cli/commands/entity_commands_test.dart test/cli/commands/build_commands_test.dart` → `+30: All tests passed!`
- `dart analyze --fatal-infos` on the changed files → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on the changed files → clean

**Slice note.** The full suite is deferred to the merge gate.
