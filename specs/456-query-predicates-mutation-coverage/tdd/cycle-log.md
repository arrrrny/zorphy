# TDD Cycle Log — 456: zorphy_query_predicates.dart mutation coverage

Scope: `zorphy_annotation/lib/src/zorphy_query_predicates.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/query-predicates-baseline \
  .dart_tool/query-predicates-mutation.xml
```

The tool found **63 mutations**. The first 10-minute command limit stopped the
run at 59/63 and left a temporary `ZorphyStartsWith` constructor-argument mutant.
That exact line was restored before rerunning with a longer limit.

Final baseline counts are recorded after the rerun completes.

## Cycle 1 result — unmodified baseline

```text
Found 63 mutations in 1 source files!
Total tests: 63
Undetected Mutations: 8 (12.70%)
Timeouts: 0
Not covered by tests: 0
```

Survivors covered sort pointer validation, null comparisons, case-sensitivity
defaults, descending wire parsing, and inclusive comparison boundaries.

## Cycle 2 — RED evidence

Added ten evaluated tests for every predicate, logical combinator, nested
resolver, malformed wire path, and sort contract. Temporarily inverting the
`ZorphySort.fromWire` pointer type check made the sort test fail:

```bash
cd zorphy && dart test -j 2 test/runtime/zorphy_query_predicates_evaluated_test.dart \
  --plain-name 'sort fromWire preserves direction and rejects malformed pointers'
```

```text
00:00 +0 -1: sort fromWire preserves direction and rejects malformed pointers [E]
  FormatException: Invalid ZorphySort wire (field is required): {field: /price, descending: false}
00:00 +0 -1: Some tests failed.
```

Command result: `cd zorphy && dart test -j 2 test/runtime/zorphy_query_predicates_evaluated_test.dart --plain-name 'sort fromWire preserves direction and rejects malformed pointers'` → `00:00 +0 -1: Some tests failed.`

The source was restored immediately after recording RED evidence.

## Post-test sweep 1

The first focused final sweep killed **61/63** mutants. The two survivors
replaced `>=` and `<=` with `==`; strict-greater and strict-less true assertions
were added so inclusive comparisons are distinguished from equality.

## Cycle 3 — GREEN and mutation verification

The focused suite passes **10/10 tests** on unmodified source. The local per-file
config names that test explicitly; aggregate CI continues to run the full runtime
suite.

```bash
dart run mutation_test -f xunit -o .dart_tool/query-predicates-final-runtime \
  .dart_tool/query-predicates-mutation.xml
```

```text
Found 63 mutations in 1 source files!
OK: 0/63 (0.00%) mutations were not detected!
Total tests: 63
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **532 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, shell syntax, and diff checks: clean.
