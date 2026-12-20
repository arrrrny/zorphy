# TDD Test List — 1198: MCP server hardening

Feature: the MCP server answers every request shape with a valid JSON-RPC 2.0
envelope, survives malformed input, and confines every filesystem tool argument
to the workspace. Backfilled from `tdd/cycle-log.md` (cycles 1–4); a row is DONE
only where the cycle log records a GREEN run of the named file.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Invalid payloads answer the protocol errors and notifications stay silent | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` | DONE |
| 2 | Filesystem tools reject escapes and create nothing outside the workspace | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` | DONE |
| 3 | Every request shape answers once, and a broken stdin shuts the loop down | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` | DONE |
| 4 | A broken stdout is reported by the queue error handler, not unhandled | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` | DONE |
| 5 | Derived write targets (entity file, enum file, enum barrel, `add_field`) are confined | `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` | DONE |
| 6 | A tool call with missing arguments answers invalid params | `zorphy/test/mcp/zorphy_mcp_server_test.dart` | DONE |
| 7 | Filesystem tools reject paths outside the workspace | `zorphy/test/mcp/zorphy_mcp_server_test.dart` | DONE |
| 8 | Invalid UTF-8 bytes answer a parse error and never kill the loop | `zorphy/test/mcp/zorphy_mcp_server_test.dart` | DONE |
| 9 | A broken stdout is reported and ends the session cleanly | `zorphy/test/mcp/zorphy_mcp_server_test.dart` | DONE |
| 10 | Params that are not an object answer invalid params | `zorphy/test/mcp/zorphy_mcp_server_test.dart` | DONE |
| 11 | Workspace confinement: lexical, absolute and symlink escapes are refused; inside aliases and dangling inside links are accepted | `zorphy/test/mcp/zorphy_mcp_server/entity_tools_test.dart` | DONE |
| 12 | Dispatch answers each method once and rejects a scalar or explicit-null `params` | `zorphy/test/mcp/zorphy_mcp_server/tool_dispatch_test.dart` | DONE |
| 13 | A symlinked descendant is never followed out of the tree by `migrate_v3` | `zorphy/test/migration/migrate_v3_runner_test.dart` | DONE |
| 14 | `ProjectValidator` lists with `followLinks: false` so a descendant link is never recursed into | `zorphy/test/cli/services/project_validator_test.dart`, `zorphy/test/runtime/project_validator_test.dart` | DONE |
| 15 | `bash scripts/check_test_pairing.sh --base origin/master` passes | `zorphy/test/release/test_pairing_gate_test.dart` | DONE |
| 16 | `bash scripts/tdd_artifact_gate.sh --base origin/master` passes | `zorphy/test/release/tdd_artifact_gate_test.dart` | DONE |
