# TDD Cycle Log — 445: List_E.dart mutation coverage

Scope: `zorphy_annotation/lib/src/List_E.dart` only. This is the sixth source file
in the all-file rollout and includes behavior fixes exposed by its tests.

## Cycle 0 — RED: real defects exposed

**RED evidence**

- `cd zorphy && dart test -j 2 test/runtime/list_e_evaluated_test.dart`
  → `00:00 +16 -2: Some tests failed.`
  - `growable creates nullable slots and remains growable` —
    `Unsupported operation: Cannot add to a fixed-length list`.
  - `identity, equal contents, and equal hashes agree` —
    `Expected: <914116688> Actual: <966752683>`.
- A direct duplicate-position probe also failed:
  `dart test -j 2 test/runtime/list_e_evaluated_test.dart --plain-name 'duplicate elements are compared by position'`
  → `Expected: false Actual: <true>`.

## Cycle 1 — baseline mutation sweep

```bash
dart run mutation_test -f xunit -o .dart_tool/list-e-baseline \
  .dart_tool/list-e-mutation.xml
```

```text
Total tests: 14
Undetected Mutations: 8 (57.14%)
Timeouts: 0
Not covered by tests: 0
```

## Cycle 2 — GREEN: behavior fixes and evaluated assertions

- `growable(length)` now passes `growable: true` to `List.filled`.
- Equality compares elements by index instead of `indexOf`.
- `hashCode` uses `Object.hashAll(_list)` so equal wrappers hash equally.

```bash
dart test -j 2 test/runtime/list_e_evaluated_test.dart
```

```text
00:00 +18: All tests passed!
```

Final mutation sweep:

```bash
dart run mutation_test -f xunit -o .dart_tool/list-e-after \
  .dart_tool/list-e-mutation.xml
```

```text
Total tests: 12
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

```bash
(cd zorphy && dart test -j 2 test/runtime)
(cd zorphy_annotation && dart test -j 2)
```

- runtime suite: **455 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending prior rollout PRs and aggregate CI.
