# TDD Test List — 1182: the patch codec classifies a wire type outside its hierarchy

Feature: a field whose type declares the Zorphy wire contract (static
`fromWire` returning `ZorphyBoundaryResult<T>`, instance `toWire`) but belongs
to no emitted hierarchy is classified as a wire type on EVERY consumption
path, not only the boundary codec (the patch-side remainder of #1035).

Backfill: derived from `tdd/cycle-log.md` (recorded 2026-12-19); every
behaviour below was driven red before green there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Patch decode of a wire-only field calls `fromWire` and re-paths violations under the field pointer | `zorphy/test/generation/issue_1182_patch_wire_type_test.dart` | COMPLETE |
| 2 | Patch encode of a wire-only field calls `toWire()` instead of emitting the live object | `zorphy/test/generation/issue_1182_patch_wire_type_test.dart` | COMPLETE |
| 3 | A `List<WireType>` element decodes/encodes through the element's wire contract | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | COMPLETE |
| 4 | A `Map<String, WireType>` value decodes/encodes through the value's wire contract | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | COMPLETE |
| 5 | A `Set<WireType>` element classifies like its List/Map siblings on both the boundary and the patch path | `zorphy/test/generation/nested_patch_wire_evaluated_test.dart` | COMPLETE |
| 6 | The wire-capability matrix row for the wire-only shape stays green on every path | `zorphy/test/release/wire_capability_matrix_test.dart` | COMPLETE |
