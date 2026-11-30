# TDD Cycle Log — 444: opt.dart mutation coverage

Scope: `zorphy_annotation/lib/src/opt.dart` only. This is the fifth source file in
the all-file rollout.

## Cycle 1 — RED: baseline mutation sweep

```bash
dart run mutation_test -f xunit -o .dart_tool/opt-baseline \
  .dart_tool/opt-mutation.xml
```

```text
Total tests: 7
Undetected Mutations: 3 (42.86%)
Timeouts: 0
Not covered by tests: 0
```

Survivors were the `isPresent`/`isEmpty` null-check inversions and removal of the
`ifPresent` consumer call.

## Cycle 2 — GREEN: evaluated runtime assertions

Added `zorphy/test/runtime/opt_evaluated_test.dart` with 12 tests covering
construction, state, extension wrapping, fallback behavior, side effects, and
mapping.

```bash
dart test -j 2 test/runtime/opt_evaluated_test.dart
```

```text
00:00 +12: All tests passed!
```

Final mutation sweep:

```bash
dart run mutation_test -f xunit -o .dart_tool/opt-after \
  .dart_tool/opt-mutation.xml
```

```text
Total tests: 7
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

No production source was changed.

## No-regression checks

```bash
(cd zorphy && dart test -j 2 test/runtime)
(cd zorphy_annotation && dart test -j 2)
```

- runtime suite: **437 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending prior rollout PRs and aggregate CI.
