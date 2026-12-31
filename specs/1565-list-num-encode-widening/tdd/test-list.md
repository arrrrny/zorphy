---
feature: 1565-list-num-encode-widening
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1565: List/Map num encode widening

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `List<num>` and `Map<K,num>` elements widen to `double` on encode and round-trip consistently | #1565 | unit/integration | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |
| A2 | `int`/`double` collection elements keep their existing scalar behavior as negative controls | #1565 | unit/integration | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `_encodeElement` widens only `num` collection elements in the boundary codec matrix | #1565 | unit | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |
| N2 | emitted list/map num codecs remain aligned with decode widening for JSON transport | #1565 | unit/integration | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |

## Out of scope

- A full mutation sweep of `encode.dart`; the matrix and changed-branch mutation evidence are in the cycle log.
- Changes to int/double collection behavior; they are negative controls only.

## Verification commands

- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart --name "num collection widening"`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
