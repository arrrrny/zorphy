---
feature: 1573-deep-hash-pair-maps
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1573: deep-hash paired map entries

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `_deepHashValue` hashes map entries as `(deepKeyHash, deepValueHash)` pairs so reordered entries are equal and hash equal | #1573 | unit | DONE | `zorphy_annotation/test/equality_test.dart` |
| A2 | `BoundaryOk.hashCode` includes `runtimeType` so distinct generic type arguments produce distinct hashes | #1573 | unit | DONE | `zorphy_annotation/test/boundary_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | nested map/list hash formulas match their ordered or unordered collection semantics | #1573 | unit | DONE | `zorphy_annotation/test/equality_test.dart`, `zorphy/test/runtime/equality_evaluated_test.dart` |
| N2 | `BoundaryOk` equal values of the same runtime type keep equal hash codes; distinct type arguments do not | #1573 | unit | DONE | `zorphy_annotation/test/boundary_test.dart` |

## Out of scope

- A repository-wide hash/equality redesign; only the Map branch and `BoundaryOk.hashCode` change.
- The pre-existing package analyzer backlog in untouched files.

## Verification commands

- `cd zorphy_annotation && dart test -j 2 test/equality_test.dart test/boundary_test.dart`
- `cd zorphy && dart test -j 2 test/runtime/equality_evaluated_test.dart`
