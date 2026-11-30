# TDD Cycle Log — 447: patch_wire.dart mutation coverage

Scope: `zorphy_annotation/lib/src/patch_wire.dart` only. This is the eighth source
file in the all-file rollout and includes a violation-metadata fix.

## Cycle 0 — RED: prefix drops violation code

**RED evidence**

- `cd zorphy && dart test -j 2 test/runtime/patch_wire_primitives_evaluated_test.dart`
  → `00:00 +5 -3: Some tests failed.`
  - `prefix re-paths every field and preserves metadata` —
    `Expected: 'max_depth_exceeded' Actual: <null>`.

Four other failures were test assumptions corrected before the production fix:
nullable `as` required `nullable: true`, date-only and local-time strings parse in
different zones, an untyped empty map is not `Map<String, Object?>`, and map
`replaceAll` intentionally discards previous entries.

## Cycle 1 — baseline mutation sweep

```bash
dart run mutation_test -f xunit -o .dart_tool/patch-wire-baseline \
  .dart_tool/patch-wire-mutation.xml
```

The tool found **265 mutants**. The 10-minute command limit stopped the run at
263/265 before it wrote a final report, leaving one temporary remove-call mutant.
That mutant was restored before any intended edit.

## Cycle 2 — GREEN: metadata fix and evaluated assertions

`prefix` now copies `code: violation.code` along with path, expected, and actual.

```bash
dart test -j 2 test/runtime/patch_wire_primitives_evaluated_test.dart
```

```text
00:00 +24: All tests passed!
```

The existing `patch_wire_evaluated_test.dart` was restored unchanged; the new
primitive suite lives in its own file.

## Post-fix sweep 1

```text
Total tests: 265
Undetected Mutations: 24 (9.06%)
Timeouts: 0
Not covered by tests: 0
```

The survivors were exact list/map violation paths, known-length arithmetic, an
ISO fractional-second regex, an isolated map `replaceAll` assertion, and five
behaviorally equivalent `opsOf` null-logic mutants. Exact assertions were added;
`opsOf` was simplified to distinguish only member presence because missing and
explicit-null `ops` intentionally emit the same violation.

The strengthened suite now has 26 passing tests.

## Final mutation result

```text
Total tests: 260
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

The unused fractional-second capture was removed from the calendar validator;
`DateTime.tryParse` still validates fractions while the regex validates the
calendar/time prefix.

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
```

- runtime suite: **499 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending prior rollout PRs and aggregate CI.
