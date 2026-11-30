# TDD Cycle Log — 451: query/sort.dart mutation coverage

Scope: `zorphy_annotation/lib/src/query/sort.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/query-sort-baseline \
  .dart_tool/query-sort-mutation.xml
```

```text
Found 12 mutations in 1 source files!
OK: 0/12 (0.00%) mutations were not detected!
Total tests: 12
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

The expanded runtime suite already killed every generated mutant. Direct tests
were added to make the sort contract explicit in the file's own increment.

## Cycle 2 — RED evidence

Added six evaluated tests for constructors/extensions, serialization, equality,
comparable ordering, null placement, and non-comparable equality; a seventh pins
the heterogeneous-comparable `TypeError` contract. Temporarily
inverting the `valA == null` return made the null-order test fail:

```bash
dart test -j 2 test/runtime/query_sort_evaluated_test.dart
```

```text
00:00 +4 -1: nulls sort first ascending and last descending [E]
  Expected: a negative value
    Actual: <1>
     Which: is not a negative value
00:00 +4 -1: Some tests failed.
```

The source was restored immediately after recording RED evidence.

## Cycle 3 — GREEN and mutation verification

The focused suite passes **7/7 tests** on unmodified source.

```bash
dart run mutation_test -f xunit -o .dart_tool/query-sort-final \
  .dart_tool/query-sort-mutation.xml
```

```text
Found 12 mutations in 1 source files!
OK: 0/12 (0.00%) mutations were not detected!
Total tests: 12
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
cd zorphy && dart test -j 2 test/release/mutation_gate_test.dart
```

- runtime suite: **500 tests passed** (499 at `12faee8` plus this PR's added heterogeneous-comparable test) on a clean rerun after mutation restoration;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer and formatter checks: clean;
- `git diff --check`: clean.

An earlier runtime invocation overlapped the active mutation sweep and correctly
failed against temporary mutants. It is not accepted as regression evidence; the
clean post-sweep rerun is authoritative.

## Aggregate status

Pending CI for the full scope including `sort.dart`.
