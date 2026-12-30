---
feature: 1506-emitter-followup
loop: outside-in
spec_criteria: 5
suite_baseline: green
---
# Test List — 1506: PR #1524 review findings on the emitter and hierarchy resolver

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | field-formal annotations union across constructors; an annotated field-formal keeps redaction/wire/domain-bool when an unannotated constructor exists | #1506 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` |
| R2 | a mismatched formal-parameter `unknownEnumValue` is diagnosed | #1506 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart` |
| R3 | generic redirect comparators reject `Object`/`Null` and incompatible generic arguments while keeping valid redirects (`List<int> -> List<num>`) | #1506 | unit | DONE | `zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart` |
| R4 | archetype-scoped `$` rewriting in computed getters preserves unrelated local `$` bindings | #1506 | unit | DONE | `zorphy/test/emission/polymorphic_class_emitter/class_spec_stage_test.dart`, `zorphy/test/emission/issue_1506_test.dart` |
| R5 | re-export prefix resolution keeps a barrel-re-exported enum prefix in generated code | #1506 | unit | DONE | `zorphy/test/emission/issue_1506_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | a nullable source is not assignable to non-nullable `Object`; `Null` is not an unconditional top target | #1506 | unit | DONE | `zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart` |
| N2 | a trailing function suffix after a generic type is rejected | #1506 | unit | DONE | `zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart` |
| N3 | named-constructor defaults do not leak into `fromTrusted` ahead of the unnamed constructor | #1506 | unit | DONE | `zorphy/test/emission/issue_1506_test.dart`, `zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart` |
