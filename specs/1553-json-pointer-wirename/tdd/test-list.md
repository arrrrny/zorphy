---
feature: 1553-json-pointer-wirename
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1553: nested delegation matches the wireName, not the field name

Backfilled (issue #1553, oracle audit G06). The RED/GREEN commands and evidence
live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a nested (entity-typed) field dispatches through its wireName: the `resolvePath` switch arm matches the `wireName` annotation value, so a field renamed for the wire still routes to the nested resolver | #1553 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the delegation target key is the wireName, while the pointer constant keeps the field's declaration identity (no collision when wireName != fieldName) | #1553 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart` |
