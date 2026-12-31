---
feature: 1669-retire-370-fallbacks
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1669: retire 3.7.0 fallbacks

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | pre-floor 3.7.0-shaped parts throw a named `UnsupportedError` naming the 3.8.1 floor and regeneration path | #1669 | unit/integration | DONE | `zorphy_annotation/test/archetype_bases_test.dart`, `zorphy_annotation/test/legacy_part_compat_test.dart` |
| A2 | capability-declaring modern parts keep answering and propagate their internal failures | #1669 | unit | DONE | `zorphy_annotation/test/archetype_bases_test.dart`, `zorphy_annotation/test/legacy_part_compat_test.dart` |
| A3 | release constraints and generated-part floor stay at 4.0.0 / 3.8.1 across the three packages and downstream consumer | #1669 | static/integration | DONE | `zorphy/test/release/dependency_constraints_unchanged_test.dart`, `scripts/check_lockstep_consumer.sh` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | both capability extensions reject pre-floor shape without dynamic member lookup | #1669 | unit | DONE | `zorphy_annotation/test/archetype_bases_test.dart` |
| N2 | legacy compatibility fixtures keep null/wire behavior only for supported capability-declaring parts | #1669 | unit/integration | DONE | `zorphy_annotation/test/legacy_part_compat_test.dart` |
| N3 | 3.7.0 fallback suppression never changes supported modern-part behavior or internal propagation | #1669 | unit | DONE | `zorphy_annotation/test/archetype_bases_test.dart`, `zorphy_annotation/test/legacy_part_compat_test.dart` |

## Out of scope

- A repository-wide compatibility redesign; only the 3.7.0 fallback paths and 4.0.0 floor change.
- The pre-existing timing-threshold benchmark failure in untouched patch code.

## Verification commands

- `cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart test/legacy_part_compat_test.dart`
- `cd zorphy && dart test -j 2 test/release/dependency_constraints_unchanged_test.dart test/cli/issue_1455_regression_test.dart`
- `bash scripts/check_lockstep_consumer.sh`
