---
feature: 1564-enum-sort-guard
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1564: cross-type enum sort guard

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `ZorphySort.compare` ties cross-type enum operands instead of ordering by `.index` | #1564 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_combinators_test.dart` |
| A2 | `ZorphyKeySort.compare` ties cross-type enum operands and same-type enums keep ordinal ordering | #1564 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_combinators_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | enum operands of different runtime types return comparator tie value `0` | #1564 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_combinators_test.dart` |
| N2 | same-runtime-type enums still compare declaration indices in both sort implementations | #1564 | unit | DONE | `zorphy_annotation/test/zorphy_predicates_combinators_test.dart` |

## Out of scope

- A repository-wide sort redesign; only enum branches in `ZorphySort` and `ZorphyKeySort` change.
- Full suite; the merge gate owns the complete test run.

## Verification commands

- `cd zorphy_annotation && dart test -j 2 test/zorphy_predicates_combinators_test.dart test/zorphy_key_sort_test.dart test/zorphy_query_predicates_test.dart test/zorphy_field_test.dart test/query/compare_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
