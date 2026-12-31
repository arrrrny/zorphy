---
feature: 1561-patchwire-uint8list-range
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1561: PatchWire Uint8List range guard

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `PatchWire` rejects every out-of-range `List<int>` byte with one `FieldViolation` instead of silent masking | #1561 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| A2 | valid `[0,127,255]`, empty lists, and existing `Uint8List` fast-path behavior remain unchanged | #1561 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | negative and greater-than-255 elements fail range validation | #1561 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| N2 | mixed in-range/out-of-range lists stop on the first violation and do not produce a masked result | #1561 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |

## Out of scope

- A full repository suite; the merge gate owns it.
- Changes to the valid `Uint8List` fast path; it remains unchanged.

## Verification commands

- `cd zorphy_annotation && dart test -j 2 test/patch_wire/wire_value_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
