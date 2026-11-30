# TDD Cycle Log — 446: patch_base.dart mutation coverage

Scope: `zorphy_annotation/lib/src/patch_base.dart` only. This is the seventh source
file in the all-file rollout and includes a wire-name fix exposed by its tests.

## Cycle 0 — RED: escaped wire name defect

**RED evidence**

- `cd zorphy && dart test -j 2 test/runtime/patch_base_evaluated_test.dart`
  → `00:00 +13 -5: Some tests failed.`
  - Three JSON tests expected `name` but actual output contained `name_`.
  - Example: `Expected: {'name': '2026-01-02T03:04:05.000Z', ...}` /
    `Actual: {'name_': '2026-01-02T03:04:05.000Z', ...}`.

Two additional failures were test-fixture assumptions: const `Never` maps reject
wrong-typed writes with `TypeError`, and the fixture entity needed value equality.

## Cycle 1 — baseline mutation sweep

```bash
dart run mutation_test -f xunit -o .dart_tool/patch-base-baseline \
  .dart_tool/patch-base-mutation.xml
```

```text
Total tests: 27
Undetected Mutations: 20 (74.07%)
Timeouts: 0
Not covered by tests: 0
```

## Cycle 2 — GREEN: wire-name fix and evaluated assertions

`toJson` now calls `wireNameFor(key)` for both function and raw values.

```bash
dart test -j 2 test/runtime/patch_base_evaluated_test.dart
```

```text
00:00 +18: All tests passed!
```

Final mutation sweep:

```bash
dart run mutation_test -f xunit -o .dart_tool/patch-base-after \
  .dart_tool/patch-base-mutation.xml
```

```text
Total tests: 28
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

- runtime suite: **473 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending prior rollout PRs and aggregate CI.
