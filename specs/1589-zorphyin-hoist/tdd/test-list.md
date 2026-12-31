---
feature: 1589-zorphyin-hoist
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1589: Hoist ZorphyIn field.get and index scalar candidates

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `ZorphyIn.matches` invokes `field.get(instance)` exactly once per entity match call | #1589 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_operators_test.dart` |
| A2 | scalar candidate lists longer than 8 use a `Set` index for membership while collections keep deep equality | #1589 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_operators_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | large scalar lists hit and miss with a single field getter call | #1589 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_operators_test.dart` |
| N2 | lists at the small-size boundary keep the linear scan; collection candidates use deep equality | #1589 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_operators_test.dart` |
| N3 | large `List`, `Map`, and `Set` candidates do not gain raw scalar `Set` identity semantics | #1589 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_operators_test.dart` |

## Out of scope

- A repository-wide predicate refactor; only `ZorphyIn.matches` and its paired test change.
- Full mutation-scope cleanup; equivalent/performance mutants remain non-behavioral and are documented in the cycle log.

## Verification commands

- `cd zorphy_annotation && dart test -j 2 test/zorphy_predicates_operators_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
