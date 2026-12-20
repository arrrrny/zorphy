# Test List — 1198: MCP server hardening

Companion to `tdd/cycle-log.md` in this directory, which carries the
RED→GREEN evidence for every cycle. States: `pending → red → green →
refactored`.

This feature hardens the MCP server's protocol envelope and workspace
confinement. The behaviors below are the ones a test asserts.

## Cycle 1-2 — JSON-RPC 2.0 envelope, workspace confinement, stdio contract

| ID | Behavior | Test file | State |
|----|----------|-----------|-------|
| A1 | Malformed JSON answers `-32700` with `id: null`; a non-object value or a batch array answers `-32600`; a request without `jsonrpc: "2.0"` answers `-32600`; a notification is dispatched and never answered | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` | green |
| A2 | A request whose `params` or tool arguments do not type-check answers `-32602` (Invalid params) | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` | green |
| A3 | Filesystem tool arguments are confined to the workspace root: a lexical escape and a symlink escape are both refused, and nothing is created outside | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart`, `zorphy/test/mcp/zorphy_mcp_server/entity_tools_test.dart` | green |
| A4 | Invalid UTF-8 bytes answer a parse error and never kill the stdio loop | `zorphy/test/mcp/zorphy_mcp_server_test.dart` | green |
| A5 | A broken stdout is reported by the queue error handler, and the session ends cleanly (non-zero) | `zorphy/test/mcp/zorphy_mcp_server_test.dart` | green |
| A6 | `tools/call` with a missing required argument answers invalid params (`-32602`), naming the argument | `zorphy/test/mcp/zorphy_mcp_server_test.dart`, `zorphy/test/cli/mcp_tools_test.dart` | green |
| A7 | A tool failure is a text result (`Error: …`), never a dropped connection; an unknown tool is reported, not ignored | `zorphy/test/mcp/zorphy_mcp_server/tool_dispatch_test.dart` | green |

## Cycle 4 — base repair: the MCP part split under the module ceiling

| ID | Behavior | Test file | State |
|----|----------|-----------|-------|
| A8 | Every `zorphy_mcp_server/` part stays at or under the 350-LOC module ceiling | `zorphy/test/release/module_size_test.dart` | green |
