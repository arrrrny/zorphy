# TDD Cycle Log — 442: intent.dart mutation coverage

Scope: `zorphy_annotation/lib/src/intent.dart` only. This is the third source file
in the all-file rollout.

## Cycle 1 — RED: baseline mutation sweep

```bash
dart run mutation_test -f xunit -o .dart_tool/intent-baseline \
  .dart_tool/intent-mutation.xml
```

```text
Total tests: 16
Undetected Mutations: 11 (68.75%)
Timeouts: 0
Not covered by tests: 0
```

## Cycle 2 — GREEN: evaluated runtime assertions

Added `zorphy/test/runtime/intent_digest_evaluated_test.dart` with exact
canonical JSON vectors, rejection messages, a known SHA-256 digest, and semantic
separation checks.

```bash
dart format test/runtime/intent_digest_evaluated_test.dart
dart test -j 2 test/runtime/intent_digest_evaluated_test.dart
```

```text
00:00 +12: All tests passed!
```

Final mutation sweep:

```bash
dart run mutation_test -f xunit -o .dart_tool/intent-after \
  .dart_tool/intent-mutation.xml
```

```text
Total tests: 16
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

No production source was changed.

## No-regression checks

```bash
cd zorphy && dart test -j 2 test/runtime
cd zorphy_annotation && dart test -j 2
```

- runtime suite: **420 tests passed**;
- annotation suite: **147 tests passed**;
- touched analyzer and formatter checks: clean;
- `git diff --check`: clean.

## Aggregate status

Pending prior rollout PRs and the separately claimed #439 survivor fix.
