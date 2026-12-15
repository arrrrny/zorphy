# TDD Test List — 1128: zero-field intent fixture base

Feature: `MockFixtureEmitter`'s `<Name>WireFixtures.corruptMaps()` declares its
`base` / `base<N>` locals only when a corruption statement references them, so a
zero-field intent no longer emits an unused local that fails a downstream
analyze gate (arrrrny/zorphy#1128).

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A zero-field intent's generated `corruptMaps()` contains no unused local | `zorphy/test/emission/mock_fixture_emitter/fixture_helpers_test.dart` | DONE |
| 2 | `dart analyze` over the generated part is clean (warnings fatal) | `zorphy/test/golden/mock_data_compile_test.dart` | DONE |

## Notes

- The pair test also pins the two positive controls: a fielded intent still
  declares and uses `base`, and a dispatch root declares no `base<N>` for a leaf
  with nothing to corrupt.
