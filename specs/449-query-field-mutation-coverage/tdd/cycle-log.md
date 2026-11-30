# TDD Cycle Log — 449: query/field.dart mutation coverage

Scope: `zorphy_annotation/lib/src/query/field.dart` only. This is the tenth source
file in the all-file rollout.

## Baseline mutation sweep

```bash
dart run mutation_test -f xunit -o .dart_tool/query-field-baseline \
  .dart_tool/query-field-mutation.xml
```

```text
Total tests: 2
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

Both generated mutants reorder the constructor's name/get/set arguments. The
annotation suite already killed them; `zorphy/test/runtime/query_field_evaluated_test.dart`
adds direct spawn-free coverage for the final aggregate runtime scope.

No production source was changed.

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
```

- runtime suite: **475 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending prior rollout PRs and aggregate CI.
