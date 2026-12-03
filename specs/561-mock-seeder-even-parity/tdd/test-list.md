# TDD Test List — 561: mock seeder even parity offset

Feature: a `bool` field's mock seed must not be emitted as an additive parity
expression `(seed + <even>) % 2 == 0` when the per-field offset is even — an
even additive constant carries no parity information
(`(seed + even) % 2 == seed % 2` for every int), so `builtin.arith.add` and
`builtin.number.negative` survive as provably unkillable equivalent mutants. The
emitter (`mock_fixture_emitter.dart` `_boolSeed`) emits `seed.isEven` for an
even offset and keeps `(seed + odd) % 2 == 0` for an odd offset (which does flip
parity). Companion to `specs/561-mock-seeder-even-parity/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | An even parity offset emits `seed.isEven`, not `(seed + even) % 2` | `zorphy/test/golden/mock_data_golden_test.dart` | DONE |
| 2 | An odd parity offset stays additive (`(seed + 961) % 2 == 0`) and is not rewritten to `seed.isEven` | `zorphy/test/golden/mock_data_golden_test.dart` | DONE |

## Notes

- The two offsets are real: `_stableOffset('isRetryable') == 248` (even) and
  `_stableOffset('inStock') == 961` (odd), so one fixture exercises both the
  rewritten and the preserved branch.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.