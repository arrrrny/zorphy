---
feature: 1457-json-to-entity-unify
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1457: unify the 3 JSON-to-Entity implementations on one shared engine

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `JsonToEntity` library facade, CLI `from-json`, and MCP `create_entity_from_json` share one inference engine and produce identical output | #1457 | unit | DONE | `zorphy/test/cli/json_to_entity_parity_test.dart`, `zorphy/test/json_to_entity_test.dart` |
| R2 | nested objects generate nested-before-root and abort before writing the root on any failure | #1457 | unit | DONE | `zorphy/test/json_to_entity/from_json_pipeline_test.dart` |
| R3 | inference emits typed `List<T>`, gates ISO-8601 before `DateTime.tryParse`, maps null to `Object?`, and escapes keywords/wire names | #1457 | unit | DONE | `zorphy/test/json_to_entity/engine_test.dart` |
| R4 | MCP sample mode forwards `prefixNested` and keeps descriptor-mode passthrough | #1457 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart`, `zorphy/test/mcp/zorphy_mcp_server_contract_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | invalid JSON roots and non-object payloads surface `NonObjectJsonException` instead of a raw cast error | #1457 | unit | DONE | `zorphy/test/json_to_entity/engine_test.dart`, `zorphy/test/json_to_entity/from_json_pipeline_test.dart` |
| N2 | the CLI keeps its flags, output paths and exit codes after rewiring onto the pipeline | #1457 | unit | DONE | `zorphy/test/cli/commands/entity_commands_test.dart`, `zorphy/test/cli/json_to_entity_parity_test.dart` |
| N3 | the MCP schema documents descriptor and sample modes with the `prefixNested` flag | #1457 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
