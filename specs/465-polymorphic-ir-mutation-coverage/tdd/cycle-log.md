# TDD Cycle Log — 465: polymorphic_ir.dart mutation coverage

Scope: `zorphy/lib/src/parser/polymorphic_ir.dart` only. No production source
change is required; this increment adds direct evaluated tests and the aggregate
scope entry.

## Cycle 1 — focused suite

The focused suite passes **18/18 tests** and covers enum contracts, diagnostic
rendering, field/node defaults, value records, `copyWith` sentinel behavior, and
graph lookup/error aggregation.

## Cycle 2 — mutation verification

The baseline and final format-aware sweeps each generated **7 mutants** and
killed **7/7**, with zero undetected, timeout, and not-covered results.

```bash
dart run mutation_test -f xunit -o .dart_tool/polymorphic-ir-final \
  .dart_tool/polymorphic-ir-mutation.xml
```

```text
Found 7 mutations in 1 source files!
OK: 0/7 (0.00%) mutations were not detected!
Total tests: 7
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **623 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.
