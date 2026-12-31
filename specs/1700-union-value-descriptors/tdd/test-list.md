---
feature: 1700-union-value-descriptors
branch: feat/issue-1700
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: 304b2a4e
updated_at: 304b2a4e
suite_baseline: green
---
# Test List — 1700: union roots and variants get a static ZorphyValueDescriptor

Backfilled for issue #1700 (scope B). The emitter excluded union roots from
the value-descriptor slice (`!node.isUnion` in `_emittable`); this list pins
the behaviors the fix restores. States: `DONE` (credited with a real asserting
test), `TODO` (no test → a behavior for the next cycle).

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | A `@ZorphyUnion` root emits a static `ZorphyValueDescriptor` like any value type | FR-1 | example | DONE | `test/runtime/entity_descriptor_generator_test.dart` |
| A2 | Every union variant emits its value descriptor (3 of 3 keys, not 0) | FR-1 | example | DONE | `test/runtime/entity_descriptor_generator_test.dart` |
| A3 | The regenerated example part carries the union root's descriptor | FR-2 | example | DONE | `test/generation/issue_231_v3_union_e2e_test.dart` |

## Inner loop: unit behaviors

### `zorphy/lib/src/emission/entity_descriptor_generator/`

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U1 | `_emittable` no longer excludes union nodes | FR-1 | example | DONE | `test/emission/entity_descriptor_generator/type_helpers_test.dart` |
| U2 | Union root and variants emit descriptors with the escaped/discriminated keys | FR-1 | example | DONE | `test/runtime/entity_descriptor_generator_test.dart` |