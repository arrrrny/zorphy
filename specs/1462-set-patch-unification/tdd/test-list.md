---
feature: 1462-set-patch-unification
loop: outside-in
spec_criteria: 5
suite_baseline: green
---
# Test List — 1462: `SetPatchOp`/`SetPatchDelta`, unified descriptor APIs, aligned archetypes

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `SetPatchDelta<E>` diffs, applies, composes and inverts set fields with element-level `changedPaths` and canonical pointer tokens | #1462 | unit | DONE | `zorphy_annotation/test/set_patch_delta_test.dart` |
| R2 | `SetPatchOp<E>` encodes/applies set add/remove/replace operations and `SetReplaceAll` compares structurally | #1462 | unit | DONE | `zorphy_annotation/test/set_patch_op_test.dart` |
| R3 | a set delta travels every matrix path as a wrapped `SetPatchDelta` envelope, never a bare array, with strict-mode duplicate detection parity | #1462 | unit | DONE | `zorphy/test/release/wire_capability_matrix_test.dart`, `zorphy/test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart` |
| R4 | `ZorphyWireDescriptor<T>` is the common decode seam implemented by the type, intent, state and union descriptors | #1462 | unit | DONE | `zorphy_annotation/test/zorphy_entity_descriptor_test.dart`, `zorphy_annotation/test/zorphy_intent_descriptor_test.dart` |
| R5 | runtime hardenings: descriptive `StateError` from `ZorphyField.get/set`, duplicate-`typeName` `StateError`, root-safe lens join, empty-`principalKey` `ArgumentError` | #1462 | unit | DONE | `zorphy_annotation/test/zorphy_field_test.dart`, `zorphy_annotation/test/lens_test.dart`, `zorphy_annotation/test/wire_codec_table_test.dart`, `zorphy_annotation/test/archetypes_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | same-length different-content set deltas compare unequal and encoded ops round-trip through `zorphyPointerToken` element paths | #1462 | unit | DONE | `zorphy_annotation/test/set_patch_delta_test.dart` |
| N2 | the emitter's `_setDeltaDecode` List branch decodes through `setValue(..., strict: mode == ZorphyWireMode.strict)` | #1462 | unit | DONE | `zorphy/test/emission/polymorphic_patch_emitter/method_helpers_test.dart` |
| N3 | the public barrel surface pins `ZorphyField`/`ZorphyWireMode` exports and hides internal token helpers | #1462 | unit | DONE | `zorphy/test/api/api_summary_golden_test.dart`, `zorphy/test/api/public_surface_test.dart` |

AC2's query-predicates doc correction and v4 deprecation notes are documentation
only (verified by `dart analyze` and the cycle-log), so no runtime test row is
owed; the AC5 3.7.x shims were assessed NOT safe to retire and remain covered by
the committed part-compatibility tests.
