# TDD Cycle Log — 452: zorphy_wire_mode.dart mutation coverage

Scope: `zorphy_annotation/lib/src/zorphy_wire_mode.dart` only.

## Cycle 1 — unmodified baseline: zero mutants

```bash
dart run mutation_test -f all -o .dart_tool/wire-mode-baseline \
  .dart_tool/wire-mode-mutation.xml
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
`zorphy_wire_mode.dart` row with `0 / 0`, which is the gate's completeness
evidence for zero-mutant files.

## Cycle 2 — RED evidence

Added a direct runtime test for the public `tolerant`/`strict` vocabulary and
declaration order. Temporarily swapping the enum declarations
made the test fail:

```bash
dart test -j 2 test/runtime/wire_mode_evaluated_test.dart
```

```text
00:00 +0 -1: wire modes preserve their public vocabulary and order [E]
  Expected: [ZorphyWireMode:ZorphyWireMode.tolerant, ZorphyWireMode:ZorphyWireMode.strict]
    Actual: [ZorphyWireMode:ZorphyWireMode.strict, ZorphyWireMode:ZorphyWireMode.tolerant]
     Which: at location [0] is ZorphyWireMode:<ZorphyWireMode.strict> instead of ZorphyWireMode:<ZorphyWireMode.tolerant>
00:00 +0 -1: Some tests failed.
```

The source was restored immediately after recording RED evidence.

## Cycle 3 — GREEN and mutation verification

The focused suite passes **1/1 test** on unmodified source. The final sweep used
`-f all` and again reported zero mutants with the same-run HTML `0 / 0` row.

## No-regression checks

```bash
(cd zorphy && dart test -j 2 test/runtime)
(cd zorphy_annotation && dart test -j 2)
(cd zorphy && dart test -j 2 test/release/mutation_gate_test.dart)
```

- runtime suite: **500 tests passed** (499 at `12faee8` plus this PR's added heterogeneous-comparable test);
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer and formatter checks: clean;
- `git diff --check`: clean.

## Aggregate status

Pending CI for the full scope including `zorphy_wire_mode.dart`.
