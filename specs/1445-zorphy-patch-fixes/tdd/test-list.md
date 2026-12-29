---
feature: 1445-zorphy-patch-fixes
loop: outside-in
spec_criteria: 6
suite_baseline: green
---
# Test List — 1445: zorphy patch wire/correctness fixes

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `MapPatchDelta.toWire()` round-trips through `ZorphyPatchWire.mapDelta` and `PatchValue.compose` throws a descriptive `StateError` for a non-empty delta onto `PatchSet(null)` | #1445 | unit | DONE | `zorphy_annotation/test/patch_values_test.dart`, `zorphy_annotation/test/patch_wire/op_decode_test.dart` |
| R2 | `PatchNested.compose` keeps the wrapper and `PatchBase.changedPaths` expands leaf pointers for any `ZorphyPatch` nest | #1445 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart` |
| R3 | `PatchBase.toWire` refuses Function values (no wire form) | #1445 | unit | DONE | `zorphy_annotation/test/patch_base_test.dart`, `zorphy/test/runtime/patch_base_evaluated_test.dart` |
| R4 | `<DateTime>` map keys enforce a valid ISO calendar (including compact ISO) | #1445 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| R5 | `_listDelta` validates the upsert index against the known length and `_opsOf`/`_opsPathOf` recognize all four reserved keys | #1445 | unit | DONE | `zorphy_annotation/test/patch_wire/op_decode_test.dart`, `zorphy_annotation/test/patch_wire/patch_decode_test.dart`, `zorphy/test/runtime/collection_element_delta_test.dart` |
| R6 | `ZorphyBoundaryResult` ergonomics (toString, violation.code in message, unmodifiable violations, type in hashCode) | #1445 | unit | DONE | `zorphy_annotation/test/boundary_test.dart`, `zorphy_annotation/test/boundary_result_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `MapPatchDelta.toWire` envelope `{ops: [...]}` unwraps on decode instead of decoding as a literal replacement | #1445 | unit | DONE | `zorphy_annotation/test/patch_wire/op_decode_test.dart`, `zorphy_annotation/test/patch_wire/patch_decode_test.dart` |
| N2 | `PatchValue`/`PatchSet` wire round-trip through the shared wire-value decoder | #1445 | unit | DONE | `zorphy_annotation/test/patch_values_test.dart`, `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
