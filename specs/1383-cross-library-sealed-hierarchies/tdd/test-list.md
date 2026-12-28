---
feature: 1383-cross-library-sealed-hierarchies
loop: outside-in
spec_criteria: 5
suite_baseline: green
---
# Test List — 1383: cross-library sealed hierarchies compile under Dart 3

Backfilled (issue #392, scope B). The cycle evidence, root causes and
RED/GREEN commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a cross-library sealed hierarchy compiles with zero errors and executes (#1383) | #1383 | example | DONE | `zorphy/test/generation/issue_278_cross_library_base_merge_test.dart` |
| R2 | `builder_core` resolves the package root from the build package config, falling back to the downstream-only closure when unresolvable | #1383 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_test.dart` |
| R3 | each generated part references only the nodes its own library declares (locality filters on descriptor, patch, codec, pointer and mock emitters) | #1383 | unit | DONE | `zorphy/test/emission/entity_descriptor_generator/type_helpers_test.dart`, `zorphy/test/emission/polymorphic_patch_emitter/method_helpers_test.dart`, `zorphy/test/emission/json_pointer_emitter_test.dart`, `zorphy/test/emission/polymorphic_class_emitter/class_spec_stage_test.dart` |
| R4 | the example's crosslib output analyzes clean under `--fatal-infos` with the `.zorphy.dart` analysis exclusion removed | #1383 | example | DONE | `dart analyze --fatal-infos lib/crosslib` in `zorphy/example` |
| R5 | an empty intermediate patch returns the target unchanged on `apply`; a non-empty patch still throws for foreign targets | #1383 | unit | DONE | `zorphy/test/emission/polymorphic_patch_emitter/method_helpers_test.dart`, `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | a root whose only leaf sits under a generic node is not described (no descriptor references a patch that was never emitted) | #1383 | unit | DONE | `zorphy/test/emission/entity_descriptor_generator/type_helpers_test.dart`, `zorphy/test/runtime/entity_descriptor_generator_test.dart` |
| N2 | the computed-getter no-op is preserved on local leaves while foreign receivers still throw | #1383 | unit | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart`, `zorphy/test/emission/issue_972_computed_getter_test.dart` |
