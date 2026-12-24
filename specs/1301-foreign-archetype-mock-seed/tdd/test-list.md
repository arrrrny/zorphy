# TDD Test List — 1301: a foreign zorphy-generated concrete seeds through its MockData

Feature: recognize a zorphy-generated archetype in a foreign package when
`_foreignMockSeeds` must pick a seedable value for a field typed with it.

Issue: arrrrny/zorphy#1301.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A concrete archetype generated in another package seeds through its MockData | `zorphy/test/emission/issue_1301_foreign_archetype_mock_seed_test.dart` | DONE |
| 2 | The existing hand-written `#1262` fixture still seeds (no regression) | `zorphy/test/emission/issue_1262_foreign_archetype_mock_seed_test.dart` | DONE |
| 3 | The `foreignMockContracts` group still exercises the local contract and refusal paths | `zorphy/test/shared_part_builder_test.dart` | DONE |
| 4 | The full `dart test -j 2` suite passes on this commit | the whole suite (see `cycle-log.md`) | DONE |
| 5 | `dart analyze --fatal-infos` is clean | `dart analyze --fatal-infos` in `zorphy` | DONE |
