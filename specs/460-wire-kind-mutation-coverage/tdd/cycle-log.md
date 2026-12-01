# TDD Cycle Log — 460: wire_kind.dart mutation coverage

Scope: `zorphy/lib/src/emission/wire_kind.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/wire-kind-baseline \
  .dart_tool/wire-kind-mutation.xml
```

```text
Found 5 mutations in 1 source files!
Total tests: 5
Undetected Mutations: 2 (40.00%)
Timeouts: 0
Not covered by tests: 0
```

The survivors changed `-` to `+` inside the `nonStringKeyMap` and
`scalarCatchAll` matrix-key strings.

## Cycle 2 — GREEN and mutation verification

Added exact matrix-key, enum-order, classifier-set, and derived-union tests. The
focused suite passes **4/4 tests**. Final mutation and no-regression results
are recorded after completion.

## No-regression checks

- runtime suite: **549 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.
