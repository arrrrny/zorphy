---
feature: 1137-intent-value-surface
branch: feat/issue-1137
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 6
planned_at: 40b39c37
updated_at: 40b39c37
suite_baseline: green
---
# Test List — 1137: the `@ZorphyIntent` value surface and collection unmodifiability

Backfilled from `tdd/cycle-log.md` (issue #392, scope B). The intent emitter was
split into parts during this work, so several rows name a part-level suite: that
is where the behavior lives, not the aggregate.

## Acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | An emitted intent declares `copyWith` over its payload with typed parameters | intent equality / copyWith | example | DONE | `test/emission/issue_432_copywith_typed_params_test.dart` |
| A2 | An emitted intent declares value equality and `hashCode` over its payload | intent equality | example | DONE | `test/emission/intent_emitter/class_members_test.dart` |
| A3 | Two intents with equal payloads compare equal; a differing field does not | intent equality | property | DONE | `test/emission/intent_emitter/class_members_test.dart` |
| A4 | The intent's lenses read and write exactly the declared fields | lenses | example | DONE | `test/emission/intent_emitter/class_spec_test.dart` |
| A5 | A collection field of an entity, state or value is wrapped unmodifiable, and the snapshot matches across the three archetypes | collection unmodifiability | approval | DONE | `test/emission/archetype_composer/compose_stages_test.dart` |
| A6 | The intent descriptor reports the identity fields the emitter binds, so the resolver and the emitter agree | resolver agreement | example | DONE | `test/emission/intent_descriptor_test.dart` |

## Review-fixes round (PR #1138)

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| B1 | A copy that carries a collection preserves unmodifiability rather than rewrapping a mutable list | review #1138 | example | DONE | `test/emission/intent_emitter/class_members_test.dart` |
| B2 | The json-pointer surface of an intent addresses the copied field paths | review #1138 | example | DONE | `test/emission/json_pointer_emitter_test.dart` |
| B3 | The composed tail of the intent class carries the value members exactly once | review #1138 | characterization | BASELINE | `test/emission/archetype_composer/compose_tail_test.dart` |
