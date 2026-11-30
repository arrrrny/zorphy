# TDD Cycle Log — 443: lens.dart and zero-mutant completeness

Scope: `zorphy_annotation/lib/src/lens.dart` only, plus the minimum gate changes
needed to account for a source file that generates zero mutants.

## Cycle 1 — baseline: zero mutants

```bash
dart run mutation_test -f xunit -o .dart_tool/lens-baseline \
  .dart_tool/lens-mutation.xml
```

```text
Found 0 mutations in 1 source files!
Total tests: 0
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
```

The xunit report is `<testsuites/>`, so it cannot prove the file ran. The HTML
report contains the real per-file row with `0 / 0` detection counts.

## Cycle 2 — fail-closed zero-mutant evidence

- CI now runs `dart run mutation_test -f all`, producing xunit and HTML from the
  same sweep.
- The gate accepts a scoped file absent from xunit only when its HTML row says
  `0 / 0`.
- CI passes `--require-report`, so test-only expansion PRs still verify the
  complete scope.
- Regression tests cover valid zero-mutant evidence, nonzero evidence, missing
  evidence, and forced verification on test-only changes.

```bash
dart test -j 2 test/release/mutation_gate_test.dart
```

```text
00:00 +12: All tests passed!
```

## Cycle 3 — evaluated lens behavior

Added `zorphy/test/runtime/lens_evaluated_test.dart` with five tests covering
direct/composed reads and writes, sibling preservation, immutability, and all
three lens laws.

```text
00:00 +5: All tests passed!
```

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
```

- runtime suite: **425 tests passed**;
- annotation suite: **147 tests passed**;
- gate unit suite: **12 tests passed**;
- touched analyzer, formatter, shell syntax, and diff checks: clean.

## Cycle 4 — real HTML row shape

CI rejected `lens.dart` despite the valid `0 / 0` HTML row. The real report nests
a detection-rate `<tr>` inside the file row, so the parser's first-`</tr>` logic
ended the row before reaching the counts. The regression fixture now mirrors the
real multiline table, and the parser tracks nested row depth.

```text
00:00 +13: All tests passed!
```

The fixed parser also extracts
`../zorphy_annotation/lib/src/zorphy_wire_mode.dart` from the real zero-mutant
wire-mode report.

## Cycle 5 — HEAD-bound same-run evidence

The review's mtime freshness check assumed HTML was written after xunit, but
`mutation_test` writes HTML first. CI now removes the generated output directory,
runs one sweep, and records `git rev-parse HEAD` in `mutation-run.head`. The gate
requires that marker to equal the reviewed HEAD, binding both reports to the
exact commit without relying on filesystem timestamp order.

```text
00:00 +13: All tests passed!
```

## Aggregate status

Pending CI for the full scope including `lens.dart`.
