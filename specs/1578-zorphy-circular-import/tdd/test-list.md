---
feature: 1578-zorphy-circular-import
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1578: break Zorphy circular import SCC

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | all monorepo package import/export graphs contain no cyclic component | #1578 | unit/integration | DONE | `zorphy_annotation/test/zorphy_field_import_cycle_test.dart` |
| A2 | public `ZorphyField` predicate/comparable/string/bool surfaces remain source-compatible through barrels and extensions | #1578 | unit | DONE | `zorphy_annotation/test/zorphy_field_test.dart`, `zorphy_annotation/test/zorphy_field/extensions_and_index_test.dart`, `zorphy_annotation/test/zorphy_field_import_cycle_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | Tarjan finds zero 2-node SCC involving `zorphy_field.dart` and `zorphy_query_predicates.dart` | #1578 | unit/integration | DONE | `zorphy_annotation/test/zorphy_field_import_cycle_test.dart` |
| N2 | relocated predicate and extension methods remain callable on `ZorphyField` through the public barrel | #1578 | unit | DONE | `zorphy_annotation/test/zorphy_field_test.dart`, `zorphy_annotation/test/zorphy_field/extensions_and_index_test.dart` |

## Out of scope

- A repository-wide import graph rewrite; only the 1578 2-node SCC and public relocation are addressed.
- Full suite; the merge gate owns the complete run.

## Verification commands

- `cd zorphy_annotation && dart test -j 2 test/zorphy_field_import_cycle_test.dart test/zorphy_field_test.dart test/zorphy_field/extensions_and_index_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
