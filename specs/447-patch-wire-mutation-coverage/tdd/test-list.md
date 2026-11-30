# TDD Test List — 447: patch_wire.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/patch_wire.dart` as the eighth all-file
mutation target, kill every generated mutant, and preserve violation metadata
when re-pathing nested failures.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Scalar decoders preserve valid values and emit exact violations | `zorphy/test/runtime/patch_wire_primitives_evaluated_test.dart` | DONE |
| 2 | DateTime and enum decoding reject corrupt or unstable spellings | `zorphy/test/runtime/patch_wire_primitives_evaluated_test.dart` | DONE |
| 3 | Envelope, pointer, member, and field-value helpers preserve wire contracts | `zorphy/test/runtime/patch_wire_primitives_evaluated_test.dart` | DONE |
| 4 | List/map deltas and values decode all operations and fail closed | `zorphy/test/runtime/patch_wire_primitives_evaluated_test.dart` | DONE |
| 5 | `prefix` preserves path, expected, actual, and code | `zorphy/test/runtime/patch_wire_primitives_evaluated_test.dart` | DONE |
| 6 | Mutation sweep reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/patch-wire-mutation.xml` | DONE |
| 7 | Runtime/annotation suites and aggregate CI remain green | `zorphy/test/runtime/` + CI | PENDING |
