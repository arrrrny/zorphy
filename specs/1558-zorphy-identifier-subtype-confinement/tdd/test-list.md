---
feature: 1558-zorphy-identifier-subtype-confinement
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1558: identifier validation and subtype confinement

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | CLI entity and explicit-subtype names reject unsafe identifiers before generation | #1558 | unit | DONE | `zorphy/test/cli/entity_creator_test.dart` |
| A2 | MCP entity creation confines derived subtype targets inside the workspace root | #1558 | unit/integration | DONE | `zorphy/test/mcp/zorphy_mcp_server/entity_tools_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `/` and `..` in entity/subtype names produce descriptive invalid-name errors | #1558 | unit | DONE | `zorphy/test/cli/entity_creator_test.dart` |
| N2 | every derived subtype target is checked against the exact workspace confinement boundary | #1558 | unit/integration | DONE | `zorphy/test/mcp/zorphy_mcp_server/entity_tools_test.dart` |

## Out of scope

- A repository-wide identifier/parser redesign; only the named CLI/MCP validation paths change.
- Full suite; the merge gate owns the complete run.

## Verification commands

- `cd zorphy && dart test -j 2 test/cli/entity_creator_test.dart`
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/entity_tools_test.dart`
