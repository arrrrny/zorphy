# TDD Test List — 1182: the patch codec classifies a wire type outside its hierarchy

Feature: a field whose type declares the Zorphy wire contract but belongs to no
emitted hierarchy (`PriceWire`) travels through `toWire()` / `fromWire()` on
the patch path exactly like a hierarchy node, for the scalar, `List`, `Set` and
`Map` shapes, and the boundary codec classifies the same shapes.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The patch decodes a wire-only field through `PriceWire.fromWire(map).fold<PriceWire?>(...)`, never `ZorphyPatchWire.as<PriceWire>(...)` | `zorphy/test/generation/issue_1182_patch_wire_type_test.dart` | DONE |
| 2 | The patch encodes a wire-only field through `.toWire()`, never the live object | `zorphy/test/generation/issue_1182_patch_wire_type_test.dart` | DONE |
| 3 | A `List<PriceWire>` element and a `Map<String, PriceWire>` value route the same way | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | DONE |
| 4 | The nested evaluated program round-trips the wire-only field through both codecs, with a re-pathed `/price/amount` violation | `zorphy/test/generation/nested_patch_wire_evaluated_test.dart` | DONE |
| 5 | A `Set<PriceWire>` element classifies as a wire type on the boundary codec too (the Set branch forwards `wireTypes`) | `zorphy/test/generation/nested_patch_wire_evaluated_test.dart`, `zorphy/test/emission/boundary_codec_emitter_test.dart` | DONE |
| 6 | The wire-capability matrix runs the same program, so the wire-only row is enforced on the patch/nested-entity path | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |

## Not covered by a test, and why

- none
