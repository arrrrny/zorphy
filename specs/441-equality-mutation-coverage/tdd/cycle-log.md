# TDD Cycle Log — 441: equality.dart mutation coverage

Scope: `zorphy_annotation/lib/src/equality.dart` only. This is the second source
file in the all-file rollout.

## Cycle 0 — RED: comparator inversion probe

**RED evidence**

In a disposable worktree at `465bc89`, the `ListEquality.operator ==` runtime-type
comparison was deliberately inverted to `!=` and the evaluated suite was run:

- `cd zorphy && dart test -j 2 test/runtime/equality_evaluated_test.dart`
  → `00:00 +22 -1: Some tests failed.`
  - `list comparators compare by concrete generic runtime type` —
    `Expected: <Instance of 'ListEquality<Object?>'> Actual: <Instance of 'ListEquality<Object?>>'>`.

The scratch mutation was reverted immediately. This proves the comparator
assertions fail when the production relation is wrong.

## Cycle 1 — RED: baseline mutation sweep

Command run from `zorphy/` with the local annotation override:

```bash
dart run mutation_test -f xunit -o .dart_tool/equality-baseline \
  .dart_tool/equality-mutation.xml
```

The baseline scope targeted `../zorphy_annotation/lib/src/equality.dart` and ran
the annotation package suite.

```text
Total tests: 80
Undetected Mutations: 9 (11.25%)
Timeouts: 0
Not covered by tests: 0
```

Survivors:

- lines 24 and 53: `identical(...) || runtimeType == runtimeType` changed to
  `&&` (equivalent because identity implies equal runtime types);
- lines 24 and 53: runtime-type equality inverted;
- lines 43 and 77: null ternaries inverted;
- line 128: `ZorphyCollections.equals` arguments swapped;
- lines 110 and 115: set/map hash fold addition changed to subtraction.

## Cycle 2 — GREEN: evaluated runtime assertions

Added `zorphy/test/runtime/equality_evaluated_test.dart` with 22 behavior tests
covering comparator identity, deep list/map equality and hashing, shallow
collection helpers, null handling, nested collections, and the static wrapper.

```bash
dart format test/runtime/equality_evaluated_test.dart
dart test -j 2 test/runtime/equality_evaluated_test.dart
```

```text
00:00 +22: All tests passed!
```

The equivalent `||` branches will be removed from production source rather than
allowlisted. An asymmetric fallback object will prove the wrapper preserves
argument order.

The first post-test sweep killed 77/80 and left only the two equivalent `||`
branches plus the wrapper argument swap:

```text
Total tests: 80
Undetected Mutations: 3 (3.75%)
Timeouts: 0
Not covered by tests: 0
```

Removed the redundant `identical(...) ||` guards; identity already implies equal
runtime types, so this is behavior-preserving. Added an asymmetric fallback
object that distinguishes `equals(left, right)` from `equals(right, left)`.

```bash
dart test -j 2 test/runtime/equality_evaluated_test.dart
dart analyze --fatal-infos test/runtime/equality_evaluated_test.dart
dart analyze --fatal-infos lib/src/equality.dart
```

```text
00:00 +23: All tests passed!
No issues found!
```

## Final mutation result

```bash
dart run mutation_test -f xunit -o .dart_tool/equality-final \
  .dart_tool/equality-mutation.xml
```

```text
Total tests: 76
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

The two redundant guards removed four generated mutants in total; every
remaining mutant is killed.

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
```

- runtime suite: **408 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer and formatter checks: clean;
- `git diff --check`: clean.

## Aggregate status

Pending the final post-refactor sweep and PR #440's aggregate gate.
