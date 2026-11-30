# TDD Cycle Log — 448: patch.dart mutation coverage

Scope: `zorphy_annotation/lib/src/patch.dart` only. This is the ninth source file
in the all-file rollout.

## Cycle 0 — RED evidence

**RED evidence**

Temporarily removing the `runtimeType` guard from `PatchUnchanged.operator ==`
made distinct generic instantiations compare equal:

```bash
cd zorphy && dart test -j 2 test/runtime/patch_algebra_evaluated_test.dart \
  --plain-name 'unchanged equality, hash, string, and fold are exact'
```

```text
00:00 +0 -1: PatchValue details unchanged equality, hash, string, and fold are exact [E]
  Expected: false
    Actual: <true>
00:00 +0 -1: Some tests failed.
```

The source was restored immediately after recording RED evidence.

Command result: `cd zorphy && dart test -j 2 test/runtime/patch_algebra_evaluated_test.dart --plain-name 'unchanged equality, hash, string, and fold are exact'` → `00:00 +0 -1: Some tests failed.`

## Cycle 1 — baseline mutation sweep

```bash
dart run mutation_test -f xunit -o .dart_tool/patch-baseline \
  .dart_tool/patch-mutation.xml
```

```text
Total tests: 139
Undetected Mutations: 18 (12.95%)
Timeouts: 0
Not covered by tests: 0
```

## Cycle 2 — evaluated algebra assertions

Added `zorphy/test/runtime/patch_algebra_evaluated_test.dart` with 20 tests for
`Patch.fromJson`, algebra extensions, `PatchValue`, `PatchNested`, list/map
operations, and list/map deltas. The suite asserts exact wire maps, hashes,
strings, identity preservation, composition, inversion, and diff edge cases.

```bash
dart test -j 2 test/runtime/patch_algebra_evaluated_test.dart
```

```text
00:00 +20: All tests passed!
```

## Post-test sweep 1

```text
Total tests: 139
Undetected Mutations: 13 (9.35%)
Timeouts: 0
Not covered by tests: 0
```

The survivors were redundant identity guards, two-way generic runtime-type
checks, direct append application, nonempty delta composition, and nonempty
inversion. Identity guards were removed without dropping the required
runtime-type symmetry checks. Direct two-way equality, append, compose, and
invert assertions were added; the strengthened suite has 22 passing tests.

## Final mutation result

```text
Total tests: 135
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
```

- runtime suite: **495 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending prior rollout PRs and aggregate CI.
