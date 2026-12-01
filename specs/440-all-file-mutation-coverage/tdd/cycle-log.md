# TDD Cycle Log — all-file mutation rollout, file 1

Scope: `zorphy_annotation/lib/src/boundary.dart` only. Production behavior is
unchanged; this cycle adds evaluated tests and expands the enforced mutation
manifest by one file.

## Cycle 1 — RED: baseline mutation sweep

Command run from `zorphy/` with the local annotation override:

```bash
dart run mutation_test -f xunit -o .dart_tool/boundary-baseline \
  .dart_tool/boundary-mutation.xml
```

The baseline scope targeted `../zorphy_annotation/lib/src/boundary.dart` and ran
the annotation package suite.

```text
Found 38 mutations in 1 source files!
Total tests: 38
Undetected Mutations: 5 (13.16%)
Timeouts: 0
Not covered by tests: 0
```

Survivors:

- line 69: `violations.length == 1` changed to `!= 1`;
- line 110: `Object.hash(BoundaryOk, value)` arguments reordered;
- line 192: three `Object.hash(path, expected, actual, code)` arguments reordered.

## Cycle 2 — GREEN: evaluated runtime assertions

Added `zorphy/test/runtime/boundary_result_evaluated_test.dart` before any
production edit. The tests assert exact zero/one/many-violation messages and the
public ordered hash values, and cover both fold arms plus equality symmetry.

```bash
dart format test/runtime/boundary_result_evaluated_test.dart
dart test -j 2 test/runtime/boundary_result_evaluated_test.dart
```

```text
00:00 +9: All tests passed!
```

The same mutation scope was then run against the new evaluated test file:

```bash
dart run mutation_test -f xunit -o .dart_tool/boundary-after \
  .dart_tool/boundary-mutation.xml
```

```text
Found 38 mutations in 1 source files!
Total tests: 38
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## Cycle 3 — fail-closed report completeness

The gate previously accepted any nonzero 100% report, even when a configured
source file was absent. Added a manifest-to-xunit `classname` completeness check
and a regression test that omits `lib/src/other.dart` from an otherwise green
report.

```bash
dart test -j 2 test/release/mutation_gate_test.dart
```

```text
00:00 +8: All tests passed!
```

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
cd zorphy && dart analyze --fatal-infos
cd zorphy_annotation && dart analyze --fatal-infos lib/src/boundary.dart
```

Results:

- runtime suite: **385 tests passed**;
- annotation suite: **147 tests passed**;
- both analyzer runs: **No issues found**;
- touched Dart files: formatter clean;
- `bash -n scripts/mutation_gate.sh`: clean.

## Aggregate status

The new file is 38/38 killed. The aggregate five-file scope still has the three
pre-existing survivors owned by issue #439; the aggregate gate remains pending
until that separately claimed work lands. No exclusion or allowlist was added.

## Cycle 4 — region_parser.dart survivor kill set (row 49, PR #533)

The aggregate `mutation_gate` on head `af3e238` reported 13 surviving mutants
in `lib/src/merge/region_parser.dart`. The supplement adds focused pins to
`test/runtime/region_parser_survivors_test.dart` (region content bounds,
preserve/generated branch polarity, and the string/comment scanner resume
paths) and rewrites the `_enclosingDeclaration` containment test from
`line >= d.startLine && line < d.endLine` to
`line.clamp(d.startLine, d.endLine - 1) == line`.

**RED evidence (commands run from `zorphy/`):**

- Drift probe of the new containment bound — mutate
  `line.clamp(d.startLine, d.endLine - 1)` to `line.clamp(d.startLine, d.endLine)`
  (the reachable `end + 1` drift, the only boundary the rewrite leaves
  mutable) and run the pin file:

  `dart test -j 2 --exclude-tags analyzer test/runtime/region_parser_survivors_test.dart`
  → `00:00 +34 -1: Some tests failed.`
  - failing: `survivor pins: bounds, polarity and scanner resume (row 49)
    block starting on the line after a declaration is not enclosed`

**GREEN:** the same command on the committed (pristine) tree
→ `00:00 +35: All tests passed!`.

Rationale for the rewrite: the `>=`-vs-`>` start-boundary comparison was a provably equivalent mutant — a preserve block's start
line is always a line-comment line and a declaration's `startLine` never is, so
`line == d.startLine` is unreachable and no test can distinguish the
boundary. `mutation_test` 1.8.1 has no ignore mechanism, so the equivalence
was handled the row-37 way: a behaviour-preserving production simplification
that removes the mutable boundary without exclusions or allowlists. The end
bound it introduces is mutation-visible and pinned by the RED/GREEN cycle
above. The CI aggregate `mutation_gate` remains the authority for the 13
survivors themselves.
