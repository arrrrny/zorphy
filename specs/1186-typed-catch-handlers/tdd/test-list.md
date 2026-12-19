# Spec 1186 — test list

| # | Behavior | Test | Status |
|---|---|---|---|
| 1 | No `CatchClause` without an `exceptionType` remains in any of the three packages' `lib/` (AST scan, not a grep) | `zorphy/test/audit/no_bare_catch_audit_test.dart` | DONE |
| 2 | The entity-creator result paths keep returning `EntityResult`/`EnumResult` failures for `ArgumentError` and `Exception` | `zorphy/test/runtime/entity_creator_test.dart`, `zorphy/test/cli/entity_creator_emission_test.dart` | DONE |
| 3 | The project validator keeps falling back on analyzer-rejected source | `zorphy/test/cli/services/project_validator_test.dart` | DONE |
| 4 | The version checker keeps reporting an injected `StateError` as a result message | `zorphy/test/cli/services/version_checker_test.dart` | DONE |
| 5 | The MCP dispatch keeps answering a tool failure as a text result, and the server as a JSON-RPC error | `zorphy/test/mcp/zorphy_mcp_server/tool_dispatch_test.dart`, `zorphy/test/mcp/zorphy_mcp_server_test.dart` | DONE |
| 6 | The migrator CLI keeps exiting `exitAnalysisError` on a detector failure | `zorphy_migrator/test/cli_test.dart` | DONE |
