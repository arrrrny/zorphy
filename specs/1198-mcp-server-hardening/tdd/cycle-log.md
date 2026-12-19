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
