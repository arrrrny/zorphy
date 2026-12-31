---
feature: 1552-json-pointer-escaping
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1552: RFC 6901-escape pointer constants in `JsonPointerEmitter.pointerConstFields`

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `pointerConstFields` RFC-6901-escapes wireNames containing `/` and `~` (`~` → `~0` then `/` → `~1`), while plain names stay unchanged | #1552 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart` |
| R2 | `resolvePath` round-trips escaped pointers through the same emitted constants (arm keys and lens paths share the escaped constant) | #1552 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the escape order is `~` → `~0` and then `/` → `~1` at the single constant-emission site | #1552 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart` |
