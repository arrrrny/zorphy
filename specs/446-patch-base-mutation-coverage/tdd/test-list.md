# TDD Test List — 446: patch_base.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/patch_base.dart` as the seventh all-file
mutation target, kill every generated mutant, and fix the wire-name defect
exposed by the new tests.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | Default/empty/provided constructors preserve map ownership and immutability | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 2 | Changed paths handle raw, nested-empty, nested-leaf, and escaped wire names | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 3 | Conflicting paths honor equality, ancestry, siblings, and token boundaries | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 4 | Composition delegates correctly and `toPatch` returns an independent copy | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 5 | JSON conversion handles nulls, functions, dates, enums, collections, primitives, and fallbacks | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 6 | `toJson` uses `wireNameFor` for raw and function values | `zorphy/test/runtime/patch_base_evaluated_test.dart` | DONE |
| 7 | Mutation sweep reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/patch-base-mutation.xml` | DONE |
| 8 | Runtime/annotation suites and aggregate CI remain green | `zorphy/test/runtime/` + CI | PENDING |
