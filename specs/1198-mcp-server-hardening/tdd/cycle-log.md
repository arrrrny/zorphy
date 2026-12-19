# 1198 — MCP server hardening: cycle log

Issue: arrrrny/zorphy#1198. Scope: `zorphy/lib/src/mcp/zorphy_mcp_server.dart`
plus its `zorphy_mcp_server/` parts (`entity_tools.dart`, `tool_dispatch.dart`).

## Cycle 1 — RED: protocol and confinement tests fail on the unfixed tree

The new JSON-RPC conformance and workspace-confinement suites (plus the updated
expectations for batch payloads, non-object params, invalid UTF-8 bytes and a
broken stdout) were written first and run against the unmodified tree.

**RED evidence**

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart`
  → `04:41 +2 -4: Some tests failed.`
  - `JSON-RPC 2.0 conformance invalid payloads answer the protocol errors, notifications stay silent [E]`
  - `workspace confinement filesystem tools reject escapes and create nothing outside [E]`
  - `stdio contract every request shape answers once, and a broken stdin shuts it down [E]`
  - `stdio contract a broken stdout is reported by the queue error handler, not unhandled [E]`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_test.dart`
  → `04:22 +19 -5: Some tests failed.`
  - `zorphy MCP server a tool call with missing arguments answers invalid params [E]`
  - `zorphy MCP server filesystem tools reject paths outside the workspace [E]`
  - `stdio and process lifecycle invalid UTF-8 bytes answer a parse error and never kill the loop [E]`
  - `stdio and process lifecycle a broken stdout is reported and ends the session cleanly [E]`
  - `stdio and process lifecycle params that are not an object answer invalid params [E]`

## Cycle 2 — GREEN: JSON-RPC 2.0 envelope, UTF-8 recovery, non-zero broken pipe

`_processLine` now answers instead of dropping: malformed JSON is `-32700`
with `id: null`; a non-object value or batch array is `-32600` with
`id: null`; a request without `jsonrpc: "2.0"` is `-32600`; and a request
whose `params`/arguments do not type-check is `-32602`. A valid notification
(no `id` member) is dispatched and never answered. Stdin decodes with
`Utf8Decoder(allowMalformed: true)` so one bad byte becomes `-32700` instead of
ending the stream, and a broken stdout exits non-zero.

`confineWorkspacePath` canonicalizes the workspace root and the candidate
through their nearest existing ancestor, then refuses both a lexical escape
and a symlink escape (including a not-yet-existing file under a symlinked
parent). Tool arguments are read through typed helpers (`Object?` /
`Map<String, Object?>`) instead of unchecked `dynamic` casts.

**GREEN evidence**

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/entity_tools_test.dart test/mcp/zorphy_mcp_server/tool_dispatch_test.dart`
  → `00:00 +11: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart`
  → `01:19 +6: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_test.dart`
  → `04:56 +24: All tests passed!`

## Cycle 3 — review findings on #1202: RED→GREEN

The review of head `1271879` raised 14 threads: 10 CodeRabbit inline
findings, 3 `zuraffa-review[bot]` inline findings and 1 unverified CodeRabbit
note (documentation). Each was verified against the head code before fixing;
all were still valid.

### RED evidence

With the lib changes reverted (tests kept), the new assertions fail:

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/entity_tools_test.dart`
  → fails `an absolute path through a symlinked alias of the root is accepted`.
- `cd zorphy && dart test -j 2 test/migration/migrate_v3_runner_test.dart --name 'symlinked descendant'`
  → fails `a symlinked descendant is never followed out of the tree`.
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart --name 'invalid payloads'`
  → fails `type 'Null' is not a subtype of type 'Map<dynamic, dynamic>' in type cast` (the boolean-id / scalar-params / nested-field cases).
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart --name 'derived write targets'`
  → fails at the first derived-target assertion (the enum file link was followed).

### GREEN evidence

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/entity_tools_test.dart test/mcp/zorphy_mcp_server/tool_dispatch_test.dart test/migration/migrate_v3_runner_test.dart`
  → `+21: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart`
  → `+7: All tests passed!`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_test.dart`
  → `+24: All tests passed!`
- `cd zorphy && dart format --output=none --set-exit-if-changed lib/src/mcp lib/src/migration/migrate_v3_runner.dart test/mcp test/migration/migrate_v3_runner_test.dart`
  → clean
- `cd zorphy && dart analyze lib/src/mcp lib/src/migration test/mcp test/migration/migrate_v3_runner_test.dart`
  → `No issues found!`
- `bash scripts/check_test_pairing.sh --base origin/master` → `OK`
- `bash scripts/tdd_artifact_gate.sh --base origin/master` → `pass`

### What changed

- `_handleRequest` rejects an id that is not a string, number or null with
  `-32600` (null id); an explicit null id and a notification are preserved.
- `_dispatch` rejects a scalar `params` for every method with `-32602`.
- `notifications/initialized` with an id answers `_success(id, {})`.
- `_fieldDefinitions` / `_variantDefinitions` validate nested `name`/`type`
  members and variant `name`/`fields` before the decoders cast them.
- The default `lib/src/domain/entities` output directory is confined like an
  explicit one; derived write targets (entity file, enum file, enum barrel,
  `add_field` target) are confined too.
- `confineWorkspacePath` accepts an absolute path that names the workspace
  through a symlinked alias; the doc comment no longer claims protection
  against a concurrent symlink swap (a write opens by name; no fd-relative
  write API is used).
- `more_tools.dart` handlers use the typed readers and confine
  `outputDir`/`path`/`directory`.
- The migration collectors list with `followLinks: false`, so a link inside
  the tree can no longer send reads, rewrites or stale-part deletes outside.

## Cycle 4 — late CodeRabbit findings on #1202: RED→GREEN

Two findings arrived on head `ba55d855` after the cycle-3 fixes round:
`zorphy_mcp_server.dart:242` (explicit null `params` bypasses the guard) and
`more_tools.dart:131` (the `validate` scan root and descendant links).

### RED evidence

- `cd zorphy && dart test -j 2 test/cli/services/project_validator_test.dart --name 'symlinked descendant'`
  → `Expected: <1> Actual: <2>` (the linked tree was scanned).
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart`
  → 2 failures: `type 'Null' is not a subtype of type 'Map<dynamic, dynamic>' in type cast` (explicit null params answered success) and `Expected: true Actual: <null>` (validate scanned a `lib` linked outside).

### GREEN evidence

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart`
  → `+7: All tests passed!`
- `cd zorphy && dart test -j 2 test/cli/services/project_validator_test.dart`
  → `+91: All tests passed!`
- `cd zorphy && dart test -j 2 test/runtime/project_validator_test.dart`
  → `+91: All tests passed!`
- `cd zorphy && dart format --output=none --set-exit-if-changed lib/src/mcp lib/src/cli/services/project_validator.dart test/mcp test/support`
  → clean
- `cd zorphy && dart analyze lib/src/mcp lib/src/cli/services/project_validator.dart test/mcp test/support`
  → `No issues found!`

### What changed

- `_dispatch` tests `request.containsKey('params')` instead of `params != null`:
  a PRESENT null answers `-32602`, an omitted member stays valid, and a
  notification with null params still writes no response.
- `_validate` confines `p.join(directory, 'lib')` before the scan, so a `lib`
  entry linked outside is refused at the root.
- `ProjectValidator` lists with `followLinks: false`, so a descendant link is
  never recursed into (its outside declarations no longer reach findings).
