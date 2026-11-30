# TDD Cycle Log — 450: query_iterables.dart mutation coverage

Scope: `zorphy_annotation/lib/src/query/query_iterables.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/query-iterables-baseline \
  .dart_tool/query-iterables-mutation.xml
```

```text
Found 5 mutations in 1 source files!
Total tests: 5
Undetected Mutations: 1 (20.00%)
Timeouts: 0
Not covered by tests: 0
```

The survivor removed `list.sort(...)` from `orderBy` at line 19.

## Cycle 2 — RED evidence

Added five evaluated tests for null/non-null filtering, null sorting, ascending
and descending sorting, independent list snapshots, and source immutability.
Temporarily applying the baseline's sort-removal mutant made both ordering tests
fail:

```bash
dart test -j 2 test/runtime/query_iterables_evaluated_test.dart
```

```text
00:00 +3 -1: orderBy sorts ascending without mutating the source [E]
  Expected: [1, 2, 3]
    Actual: [3, 1, 2]
00:00 +3 -2: orderBy sorts descending without mutating the source [E]
  Expected: [3, 2, 1]
    Actual: [3, 1, 2]
00:00 +3 -2: Some tests failed.
```

The source was restored immediately after recording RED evidence.

## Cycle 3 — GREEN and mutation verification

The focused suite passes **5/5 tests** on unmodified source. The first final sweep
used the annotation package's own test command and repeated the baseline survivor;
the temporary config was corrected to the aggregate gate's exact command,
`dart test -j 2 test/runtime` from `zorphy/`.

```bash
dart run mutation_test -f xunit -o .dart_tool/query-iterables-final-runtime \
  .dart_tool/query-iterables-mutation.xml
```

```text
Found 5 mutations in 1 source files!
OK: 0/5 (0.00%) mutations were not detected!
Total tests: 5
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

```bash
(cd zorphy && dart test -j 2 test/runtime)
(cd zorphy_annotation && dart test -j 2)
(cd zorphy && dart test -j 2 test/release/mutation_gate_test.dart)
```

- runtime suite: **478 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **12 tests passed**;
- touched source/test analyzer and formatter checks: clean;
- `git diff --check`: clean.

## Aggregate status

Pending CI for the full scope including `query_iterables.dart`.
