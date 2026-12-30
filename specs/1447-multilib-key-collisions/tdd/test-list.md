---
feature: 1447-multilib-key-collisions
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1447: multi-library className key collisions and cross-library leaks

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | two libraries declaring identical clean `$State`/`$Item` names do not collide in the composer maps; each part carries its own payload | #1447 | unit | DONE | `zorphy/test/emission/issue_1447_multilib_key_collision_test.dart` |
| R2 | a foreign union variant or intent leaf in the full graph never leaks into the local part; exhaustive matcher/morphing arms are withheld for cross-library unions | #1447 | unit | DONE | `zorphy/test/emission/issue_1447_multilib_key_collision_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `_elementForChild` and the internal composer/emitter maps key by `qualifiedName` (`nodeMapKey`), falling back to `className` only for empty-`qualifiedName` IR | #1447 | unit | DONE | `zorphy/test/emission/issue_1447_multilib_key_collision_test.dart` |
| N2 | `IntentEmitter._walk` dedupes by `qualifiedName` and the boundary codec/archetype composer/intent emitter/shared part builder stay green | #1447 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter_test.dart`, `zorphy/test/emission/archetype_composer_test.dart`, `zorphy/test/emission/intent_emitter_test.dart`, `zorphy/test/emission/shared_part_builder_test.dart` |
