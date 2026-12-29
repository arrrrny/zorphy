---
feature: 1392-composite-principal-key-store-map
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1392: composite `principalKey` getter must be the store's component Map

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a composite identity's `principalKey` emits the ordered component `Map<String, Object?>` matching `encodeKey`, so the real `zuraffa_core` store round-trips read/delete/compareAndSet/patch through `entity.principalKey` | #1392 | example | DONE | `zorphy/test/emission/composite_principal_key_store_roundtrip_test.dart` |
| R2 | the `<Root>Key` record typedef and `<Root>KeyField` predicates are unchanged; the entity base keeps the record typedef while the getter answers the Map | #1392 | unit | DONE | `zorphy/test/emission/composite_principal_key_test.dart`, `zorphy/test/emission/polymorphic_class_emitter_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `_principalKeyBody` emits the ordered Map literal for a composite identity | #1392 | unit | DONE | `zorphy/test/emission/polymorphic_class_emitter/class_spec_keys_test.dart` |
| N2 | the composite `principalKey` getter returns `Map<String, Object?>`, not the record literal | #1392 | unit | DONE | `zorphy/test/emission/polymorphic_class_emitter/class_spec_keys_test.dart`, `zorphy/test/emission/polymorphic_class_emitter_test.dart` |
