# TDD Cycle Log — 1746: Eliminate `zorphy_annotation.Field` collision with `code_builder.Field`

Source: `zorphy_annotation/lib/src/query/field.dart`, `zorphy_annotation/lib/src/query/filter.dart`, `zorphy_annotation/lib/src/query/filter/leaf_filters.dart`, `zorphy_annotation/lib/src/query/sort.dart`, `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart`, `zorphy_annotation/lib/src/zorphy_entity_descriptor/key_and_value_descriptors.dart`, `zorphy_annotation/lib/src/zorphy_query_predicates.dart`.

## Cycle 1 — `zorphy_annotation.dart` no longer exports bare `Field`

- **RED test**: `zorphy_annotation/test/query/field_test.dart` — group `barrel does not export bare Field (#1746)`, test `importing zorphy_annotation alongside another Field class compiles cleanly` (committed first in `1af8e1cc`, before any `lib/` edit).
- **RED evidence**:
  - `cd zorphy_annotation && dart test -j 2 test/query/field_test.dart` → `+10 -1: Some tests failed.` (`ambiguous_import`: `The name 'Field' is defined in the libraries '.../other_field.dart' and 'package:zorphy_annotation/src/query/field.dart (via package:zorphy_annotation/zorphy_annotation.dart)'.`)
- **GREEN change**: promoted the existing `ZorphyDescriptorField<TEntity, TValue>` typedef (added by #1667 and already emitted by `zorphy` 4.0.0) to be the class in `zorphy_annotation/lib/src/query/field.dart`, removed bare `Field`, updated all internal `zorphy_annotation` references, tests, example, `api.txt` goldens, and `zorphy` runtime tests, and added a compile-time `code_builder.Field` coexistence test in `zorphy/test/runtime/query_field_survivors_test.dart`.
- **GREEN evidence**:
  - `cd zorphy_annotation && dart test -j 2 test/query/field_test.dart test/legacy_part_compat_test.dart test/query/filter/leaf_filters_test.dart test/query/filter_test.dart test/query/query_iterables_test.dart test/query/sort_test.dart test/src/query/filter/leaf_filters_test.dart test/zorphy_entity_descriptor/key_and_value_descriptors_test.dart test/zorphy_entity_descriptor_test.dart test/zorphy_query_predicates_test.dart` → `+104: All tests passed!`
  - `cd zorphy && dart test -j 2 test/archetypes/query_decorators_test.dart test/runtime/entity_descriptor_evaluated_test.dart test/runtime/query_field_survivors_test.dart test/runtime/query_filter_evaluated_test.dart test/runtime/query_iterables_evaluated_test.dart test/runtime/query_sort_evaluated_test.dart test/emission/entity_descriptor_generator_test.dart` → `+61: All tests passed!`
  - `cd zorphy_annotation && dart analyze --fatal-warnings` → `No issues found!`
  - `cd zorphy_annotation/example && dart analyze --fatal-warnings && dart run` → `No issues found!`, `ALL CHECKS PASSED`
  - `cd zorphy && dart analyze --fatal-warnings` → `No issues found!`
