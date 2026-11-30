# TDD Test List — 449: query/field.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/query/field.dart` as the tenth all-file
mutation target and kill both constructor mutants.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | `Field` preserves its name and read/write accessor positions | `zorphy/test/runtime/query_field_evaluated_test.dart` | DONE |
| 2 | Read/write accessors are optional and write through without mutation | `zorphy/test/runtime/query_field_evaluated_test.dart` | DONE |
| 3 | Mutation sweep reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/query-field-mutation.xml` | DONE |
| 4 | Runtime/annotation suites and aggregate CI remain green | `zorphy/test/runtime/` + CI | PENDING |
