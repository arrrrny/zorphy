# Spec 1162 — test list

| # | Behavior | Test | Status |
|---|---|---|---|
| 1 | A tool failure strips every declared runtime prefix: `Bad state`, `Exception`, `StateError`, `ArgumentError`, `Invalid argument(s)` | `zorphy/test/mcp/zorphy_mcp_server/tool_dispatch_test.dart` | DONE |
| 2 | A message that carries no runtime prefix is left untouched | same | DONE |
| 3 | The failure result carries one text block (`Error: <message>`) and `isError: true` | same | DONE |
| 4 | The mutation ladder reaches the pair through its runtime home | `zorphy/test/runtime/tool_dispatch_test.dart` | DONE |
