---
feature: 1562-runtime-type-guard
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1562: runtimeType guard on SetReplaceAll.operator ==

Backfilled against the landed fix (#1637 merge). The RED/GREEN commands and
evidence live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `SetReplaceAll<num>({1}) != SetReplaceAll<int>({1})` in BOTH directions — the operator no longer compares `true` one way and `false` the other across distinct runtime types | #1562 | unit | DONE | `zorphy_annotation/test/set_patch_op_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | symmetry holds across subtype type-argument pairs (`num`/`int`, `num`/`double`, `int`/`double`, `Object?`/`int`): every direction is `false` | #1562 | unit | DONE | `zorphy_annotation/test/set_patch_op_test.dart` |
| N2 | same-type operands still compare equal and hash equal (negative control: the guard does not overreach) | #1562 | unit | DONE | `zorphy_annotation/test/set_patch_op_test.dart` |
| N3 | the O(N) membership pass (#1591) is preserved on the guarded operator: opposite-order equal sets compare with one membership pass, not the O(N^2) scan | #1562 | unit | DONE | `zorphy_annotation/test/set_patch_op_test.dart` |
