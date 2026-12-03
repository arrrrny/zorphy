# TDD Cycle Log — 561: mock seeder even parity offset

Scope: `zorphy/lib/src/emitters/mock_fixture_emitter.dart`. A `bool` field's
mock seed was always emitted as `(seed + <offset>) % 2 == 0`. For an **even**
per-field offset the additive constant carries no parity information
(`(seed + even) % 2 == seed % 2` for every int), so `builtin.arith.add` and
`builtin.number.negative` survive as provably unkillable equivalent mutants.
The fix emits `seed.isEven` for an even offset and keeps the additive form for
an odd offset (which does flip parity).

## Cycle 1 — RED: even offset emitted as additive parity

The new golden tests in `zorphy/test/golden/mock_data_golden_test.dart`
(`ISSUE-561 MockFixtureEmitter — even parity offset`) were run against the
pre-fix emitter (the `mock_fixture_emitter.dart` change reverted):

**RED evidence (commands run):**

```bash
cd zorphy && dart test -j 2 test/golden/mock_data_golden_test.dart
```

```text
  an even additive offset is a provably unkillable mutant
  package:matcher                               expect
  test/golden/mock_data_golden_test.dart 340:7  main.<fn>.<fn>
→ 00:01 +14 -1: Some tests failed.
Failing tests:
  test/golden/mock_data_golden_test.dart: ISSUE-561 MockFixtureEmitter — even parity offset an even parity offset emits seed.isEven, not (seed + even) % 2
```

## Cycle 2 — GREEN: even offset emits seed.isEven

`_boolSeed(fieldName, seed)` emits `seed.isEven` when `_stableOffset(fieldName)`
is even and keeps `(seed + odd) % 2 == 0` otherwise.

```bash
cd zorphy && dart test -j 2 test/golden/mock_data_golden_test.dart
```

```text
00:01 +15: All tests passed!
```
