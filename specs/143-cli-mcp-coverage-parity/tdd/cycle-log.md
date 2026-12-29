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

---

## issue 1458 — MCP protocol compliance (ping / -32602 / doctor confinement+dryRun / decodeField metadata / list+CLI parity / indexes-subtypes-clean-sourceDirs)

**RED evidence (commands run, before the fix):**

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/definitions_test.dart`
  → `+9 -5`, failing:
  - `decodeField an object-form field preserves the external marker and jsonName` → `Expected: true  Actual: <false>  the ! prefix must set isExternal` (decodeField drops the `!` marker and `jsonName`).
  - `decodeField an object-form field accepts the wireName alias for jsonName` → `Expected: 'in'  Actual: <null>` (drops the `wireName` key).
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart`
  → `+16 -11`, failing (the MCP protocol-compliance group):
  - `ping returns a result instead of -32601` → ping answered `Error: Unknown tool: ping` (isError result, not a ping result).
  - `an unknown tool returns JSON-RPC -32602` → returned an `isError` tool result instead of a JSON-RPC error with `code: -32602`.
  - `notifications/cancelled is accepted and a cancelled call is not executed` → the cancelled `create_entity` still executed (returned a `Created` result, not empty).
  - `create_entity without archetype defaults to entity` → errored (archetype required in the handler, not defaulted).
  - `create_entity exposes indexes/subtypes/generateSubtypes` → the new params were ignored (no `ZorphyIndex`/`Special` in the scaffold).
  - `create_enum/add_field accept dryRun and a dry run writes nothing` → the dry run wrote the file (dryRun ignored).
  - `doctor confines a lib symlinked outside the workspace` → `isError` was null (doctor did not confine `lib/`).
  - `list_entities lists a class annotated through an import prefix` → `Prefixed` not listed (prefixed `@z.ZorphyEntity` missed).
- `cd zorphy && dart test -j 2 test/cli/commands/inspect_commands_test.dart`
  → `ListCommand parity lists enums and classes annotated through an import prefix` → failed (CLI listed neither the enum nor the prefixed class).
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart`
  → `validate honors sourceDirs and renders line/fix metadata` → failed (sourceDirs ignored / findings rendered without `:line` or `Fix:`).

**Implementation.** All five acceptance items are implemented on `master`
(`fix/issue-1458`): `ping` + `notifications/cancelled` handlers and `-32602`
on unknown tools (`zorphy_mcp_server.dart`, `tool_dispatch.dart`); `decodeField`
preserves `jsonName`/`wireName`/`!`→`isExternal` (`definitions.dart`); `doctor`
confines `lib/` and takes optional `dryRun`, `_build` takes `clean` and returns
the full output, `_validate` takes `sourceDirs` and renders line/fix metadata,
`_listEntities` handles prefixed annotations (`more_tools.dart`); `create_entity`
exposes `indexes`/`subtypes`/`generateSubtypes` and defaults `archetype` to
`entity`, `create_enum`/`add_field` take `dryRun` (`entity_tools.dart`,
`tools.dart`); the CLI `ListCommand` lists enums and handles prefixed
annotations (`inspect_commands.dart`). Each changed `lib/**` source carries its
paired test.

**GREEN evidence (commands run, after the fix):**

- `cd zorphy && dart analyze <touched lib+test files>` → `No issues found!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart test/mcp/zorphy_mcp_server/definitions_test.dart test/mcp/zorphy_mcp_server/more_tools_test.dart` → `+34: All tests passed!` (all 7 new protocol tests green: ping, `-32602` unknown tool, notifications/cancelled not executed, archetype default, indexes/subtypes/generateSubtypes emitted, create_enum/add_field dryRun writes nothing, doctor confines a lib symlink, list_entities lists a prefixed `@z.ZorphyEntity`; plus the pre-existing suite and the bad-tool-args `-32602` classification)
- `cd zorphy && dart test test/cli/commands/inspect_commands_test.dart` → `+25: All tests passed!` (includes the new `ListCommand parity lists enums and classes annotated through an import prefix`)
- Sliced (not the whole suite): the full suite is deferred to the merge gate.


## Review-fix round — PR #1484 review findings (pool task be866aa1-fffd-4bd3-bf28-692c2160863c)

Four findings from the `zuraffa-review[bot]` review on #1484 (head 407f809a).
Fixes land on `fix/issue-1458`; no new PR (findings were on the open PR).

**Findings:**
1. 🟠 `more_tools.dart:117` `build --clean` ran one `clean build` invocation (build_runner runs clean only, never builds). The CLI `build_commands.dart:49` had the identical latent bug.
2. 🟡 `entity_tools.dart:303` malformed `indexes` threw `ArgumentError` → isError instead of -32602 (`subtypes` sibling throws `_InvalidParams`).
3. 🔵 `more_tools.dart:114` MCP build omitted `--delete-conflicting-outputs` (CLI parity).
4. 🔵 `more_tools.dart:227` `list_entities` missing enums — **stale at head**: the `EnumDeclaration` branch (more_tools.dart:223) and its test (more_tools_test.dart:76) already exist; skipped.

**RED evidence (commands run on buggy head, before the fix):**

- `cd zorphy && dart test -j 2 test/cli/commands/build_commands_test.dart -n "two separate invocations|failing clean short-circuits"` → both FAIL: single invocation `['run','build_runner','clean','build','--delete-conflicting-outputs']` (the bug); short-circuit returned 7 (build ran after clean) instead of 3.
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart -n "clean:true runs clean then build"` → FAIL: "clean:true must run build and surface its failure...: Build succeeded." (buggy single invocation = clean only → spurious success).
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart -n "malformed create_entity indexes"` → FAIL: got an isError tool result (`Duplicate --index component "id"`) instead of JSON-RPC -32602.

**Implementation.** Three lib sources fixed (each with its paired test):
- `more_tools.dart` `_build`: clean and build as two invocations; build gets `--delete-conflicting-outputs`; clean failure short-circuits with a `(clean)`-marked error.
- `build_commands.dart` `BuildCommand.run`: same two-invocation fix + clean short-circuit (the latent CLI bug the reviewer named).
- `entity_tools.dart` `_indexDefinition`: wraps `IndexDefinition.parse`, rethrows malformed specs as `_InvalidParams` → -32602.
Tests: `build_commands_test.dart` (two-invocation + short-circuit), `more_tools_test.dart` (real-subprocess clean-then-build via an offline fixture: build_runner 2.17.1, `pub get --offline`, a `build.yaml` pointing at a nonexistent builder so clean=0 / build≠0), `in_process_test.dart` (malformed indexes → -32602).

**GREEN evidence (commands run, after the fix):**

- `cd zorphy && dart test -j 2 test/cli/commands/build_commands_test.dart` → `+11: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart` → `+9: All tests passed!` (incl. the new clean-then-build real-subprocess test)
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/entity_tools_test.dart` → `+11: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_in_process_test.dart -n "malformed create_entity indexes|indexes/subtypes/generateSubtypes"` → `+2: All tests passed!` (malformed→-32602 and the valid path still green)
- `dart analyze` on all touched lib+test files → `No issues found!`

Sliced (not the whole suite): ran the touched pairs + the indexes protocol tests; full suite deferred to the merge gate (`scripts/local_ci.sh`).
