---
feature: 1385-from-json-nested-entities
branch: fix/issue-1385
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: df136c81
updated_at: df136c81
suite_baseline: green
---
# Test List — 1385: from-json generates nested entities and emits Object? (not dynamic?) for nulls

Backfilled (issue #392, scope B). The `from-json` CLI collected nested
objects/object-arrays into a `nested` list but never wrote those entity files,
and emitted a null as a nullable `dynamic` (`dynamic?`). This spec adds nested
entity generation and the null inference.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `from-json --name Order` on a fixture with nested object + object-array writes the nested entity files (`order_address`, `order_item`) | #1385 | example | DONE | `test/cli/commands/entity_commands_test.dart` |
| A2 | the generated root imports the nested entities (no dangling imports) | #1385 | example | DONE | `test/cli/commands/entity_commands_test.dart` |
| A3 | a null field emits `Object?` (not `dynamic?`) — no `unnecessary_question_mark` | #1385 | example | DONE | `test/cli/commands/entity_commands_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `_parseJsonFields` collects nested objects/object-arrays into the `nested` list | #1385 | example | DONE | `test/cli/commands/entity_commands_test.dart` |
| N2 | `FromJsonCommand.run` writes each nested entity file beside the root | #1385 | example | DONE | `test/cli/commands/entity_commands_test.dart` |
| N3 | null inference emits `Object?` for a null field, not `dynamic?` | #1385 | example | DONE | `test/cli/commands/entity_commands_test.dart` |

All rows DONE against the merged implementation (`df136c81`). No TODOs.