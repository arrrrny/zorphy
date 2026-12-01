# TDD Cycle Log — 457: archetype.dart mutation coverage

Scope: `zorphy/lib/src/archetype.dart` only.

## Cycle 1 — unmodified baseline: zero mutants

```bash
dart run mutation_test -f all -o .dart_tool/archetype-baseline \
  .dart_tool/archetype-mutation.xml
```

```text
Found 0 mutations in 1 source files!
Total tests: 0
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

The xunit report is `<testsuites/>`. The same-run HTML report contains the
`lib/src/archetype.dart` row with `0 / 0`, which is the gate's completeness
evidence for zero-mutant files.

## Cycle 2 — evaluated vocabulary

Added a direct runtime test for the five public archetype values, declaration
order, names, and indices. The focused test passes **1/1**.

## No-regression checks

- runtime suite: **533 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending CI for the full scope including `archetype.dart`.
