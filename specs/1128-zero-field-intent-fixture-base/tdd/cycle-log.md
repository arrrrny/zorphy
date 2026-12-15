# TDD Cycle Log — Issue #1128 (zero-field intent fixture base)

Append-only evidence for `arrrrny/zorphy#1128`: a zero-field intent's
generated `<Name>WireFixtures.corruptMaps()` emitted `final base = validMap();`
with no payload field or discriminator to corrupt, and `unused_local_variable`
is a warning that still fails a downstream `analyze` gate.

## Cycle 1 — RED: `corruptMaps()` declares an unused `base`

**Test-first step.** Added the AGENTS.md rule-9 pair for
`zorphy/lib/src/emission/mock_fixture_emitter/fixture_helpers.dart`:
`zorphy/test/emission/mock_fixture_emitter/fixture_helpers_test.dart`. It
asserts a zero-field intent declares no `base` local, plus the positive
controls (a fielded intent still declares and uses `base`; a dispatch root
declares no `base<N>` for a leaf with nothing to corrupt).

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/mock_fixture_emitter/fixture_helpers_test.dart`
  → `00:00 +0 -1: WireFixtures corruptMaps() a zero-field intent declares no unused base local [E]`
  → `Expected: not contains 'validMap()'`
  → `Actual: 'List<Map<String, Object?>> corruptMaps() {\n    final base = validMap();\n    final maps = <Map<String, Object?>>[];\n    return maps;'`
  → `00:00 +1 -2: Some tests failed.`

**GREEN step.** `_corruptMapsBody` now collects each target's corruption
statements first and emits `base` / `base<N>` only when one of them references
it. No generated output changed for a node that does have something to
corrupt.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/mock_fixture_emitter/fixture_helpers_test.dart`
  → `00:00 +3: All tests passed!`

## Cycle 2 — the analyze gate the issue names, with warnings fatal

**Test-first step.** The golden compile probe already splices emitted output
into a throwaway package and runs `dart analyze`, but with
`--no-fatal-warnings` it cannot see the `unused_local_variable` this issue is
about. Added a `fatalWarnings` switch to `_analyzeEmitted` and a zero-field
intent case to `zorphy/test/golden/mock_data_compile_test.dart`.

**RED evidence (command run, output excerpted, fix reverted):**

- `cd zorphy && dart test -j 2 test/golden/mock_data_compile_test.dart --name "zero-field intent"`
  → `00:00 +0 -1: ... a zero-field intent has no unused local and analyzes clean [E]`
  → `Expected: not contains 'final base = validMap();'`

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/golden/mock_data_compile_test.dart`
  → `00:02 +9: All tests passed!`
- `cd zorphy && dart analyze --fatal-infos lib/src/emission/mock_fixture_emitter/fixture_helpers.dart test/emission/mock_fixture_emitter/fixture_helpers_test.dart test/golden/mock_data_compile_test.dart`
  → `No issues found!`
