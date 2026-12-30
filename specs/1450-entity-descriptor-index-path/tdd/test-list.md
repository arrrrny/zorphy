---
feature: 1450-entity-descriptor-index-path
loop: outside-in
spec_criteria: 6
suite_baseline: green
---
# Test List — 1450: EntityDescriptor pointer/conflict/wire fixes + @ZorphyIndex.path resolution

Backfilled (issue #392, scope B). RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| E1 | `EntityDescriptor.conflictingPaths` delegates to the patch algebra and intersects wire keys | #1450 | unit | DONE | `zorphy/test/runtime/entity_descriptor_generator_test.dart` |
| E2 | `fieldByPath` tokenizes/honors wire names and RFC 6901 slash (not dotted) nested pointers, tolerating missing slashes | #1450 | unit | DONE | `zorphy/test/runtime/entity_descriptor_generator_test.dart` |
| E3 | `migrateWire` emits bound-name/null with no unbound bare identifier; schemaVersion and getter emit correctly | #1450 | unit | DONE | `zorphy/test/runtime/entity_descriptor_generator_test.dart` |
| E4 | a nested `@ZorphyIndex.path` on a computed-getter root emits a valid setter; index component emits the field wire name | #1450 | unit | DONE | `zorphy/test/emission/entity_descriptor_generator/indexes_class_test.dart` |
| E5 | the resolver rejects a sealed non-copyable intermediate and walks `allSupertypes` so inherited fields resolve in dotted index paths | #1450 | unit | DONE | `zorphy/test/parser/hierarchy_resolver_test.dart` |
| E6 | end-to-end descriptor generation compiles and resolves nested slash pointers (build_runner probe) | #1450 | integration | DONE | `zorphy/test/emission/entity_descriptor_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `sections_a` conflictingPaths/fieldByPath/migrateWire emit valid, compiled descriptor code | #1450 | unit | DONE | `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart` |
| N2 | nested index on a computed-getter root emits a valid setter; component uses the field wire name | #1450 | unit | DONE | `zorphy/test/emission/entity_descriptor_generator/indexes_class_test.dart` |
