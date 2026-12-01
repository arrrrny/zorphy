# TDD Cycle Log — 455: query/filter.dart mutation coverage

Scope: `zorphy_annotation/lib/src/query/filter.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/query-filter-baseline \
  .dart_tool/query-filter-mutation.xml
```

```text
Found 61 mutations in 1 source files!
Total tests: 61
Undetected Mutations: 5 (8.20%)
Timeouts: 0
Not covered by tests: 0
```

Survivors were the `Nested` null-check inversion and `>=`/`<=` boundary
replacements in `Gte` and `Lte`.

## Cycle 2 — RED evidence

Added twelve evaluated tests covering every filter class, logical combinator,
nested branch, and field extension. Temporarily applying the baseline's nested
null inversion made the nested test fail:

```bash
cd zorphy && dart test -j 2 test/runtime/query_filter_evaluated_test.dart \
  --plain-name 'nested handles null, scalar, empty iterable, and any element'
```

```text
00:00 +0 -1: nested handles null, scalar, empty iterable, and any element [E]
  Expected: true
    Actual: <false>
00:00 +0 -1: Some tests failed.
```

Command result: `cd zorphy && dart test -j 2 test/runtime/query_filter_evaluated_test.dart --plain-name 'nested handles null, scalar, empty iterable, and any element'` → `00:00 +0 -1: Some tests failed.`

The source was restored immediately after recording RED evidence.

## Post-test sweep 1

The first final sweep killed **59/61** mutants. The two survivors replaced
`>=` and `<=` with `==`; strict-greater and strict-less assertions were added so
inclusive comparisons are distinguished from equality.

## Cycle 3 — GREEN and mutation verification

The focused suite passes **12/12 tests** on unmodified source.

```bash
dart run mutation_test -f xunit -o .dart_tool/query-filter-final-runtime \
  .dart_tool/query-filter-mutation.xml
```

```text
Found 61 mutations in 1 source files!
OK: 0/61 (0.00%) mutations were not detected!
Total tests: 61
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **522 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending CI for the full scope including `query/filter.dart`.
