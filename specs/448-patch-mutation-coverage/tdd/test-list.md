# TDD Test List — 448: patch.dart mutation coverage

Feature: add `zorphy_annotation/lib/src/patch.dart` as the ninth all-file mutation
target and kill every generated mutant without weakening the patch algebra.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Legacy `Patch.fromJson` and algebra extension methods preserve their contracts | `zorphy/test/runtime/patch_algebra_evaluated_test.dart` | DONE |
| 2 | `PatchValue` shape, fold, equality, hash, and string behavior are exact | `zorphy/test/runtime/patch_algebra_evaluated_test.dart` | DONE |
| 3 | `PatchNested` delegation, composition, inversion, equality, hash, and string behavior are exact | `zorphy/test/runtime/patch_algebra_evaluated_test.dart` | DONE |
| 4 | List/map operation apply, equality, hash, and string behavior are exact | `zorphy/test/runtime/patch_algebra_evaluated_test.dart` | DONE |
| 5 | List/map delta diff, identity, composition, inversion, wire, equality, and hash behavior are exact | `zorphy/test/runtime/patch_algebra_evaluated_test.dart` | DONE |
| 6 | Mutation sweep reports zero survivors, timeouts, and not-covered mutants | `zorphy/.dart_tool/patch-mutation.xml` | DONE |
| 7 | Runtime/annotation suites and aggregate CI remain green | `zorphy/test/runtime/` + CI | PENDING |
