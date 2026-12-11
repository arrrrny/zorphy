# TDD Test List — 1002: collection-enum codecs on the patch wire

Feature: `_encodeValue` / `_readValue` in the polymorphic patch emitter treat an
enum as a recursive wire kind, so a patch field whose type is an enum — scalar,
nullable, nested, or inside a `List` / `Set` / `Map` — round-trips through
`toWire` / `fromWire` instead of carrying a raw enum instance on the wire.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `List<enum>`, `Map<String, enum>` and `Set<enum>` patch fields encode as wire names and decode through `enumByName`, not a raw cast | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | COMPLETE |
| 2 | A nullable enum field keeps its null branch on both the encode and the decode side | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | COMPLETE |
| 3 | One level of nesting (`List<List<enum>>`, `Map<String, List<enum>>`) recurses with the same wire kind | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | COMPLETE |
| 4 | The patch field list carries the IR's `isEnum` / `enumElementTypes`, so the scalar enum metadata reaches the emitter | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | COMPLETE |
| 5 | An emitted collection-of-enum patch round-trips end to end through `toWire` / `fromWire` at runtime | `zorphy/test/runtime/enum_collection_patch_wire_test.dart` | COMPLETE |
| 6 | The golden patch contract pins the emitted enum fragments byte for byte | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | COMPLETE |
| 7 | The wire capability matrix records the enum collection case as covered instead of the #313 omission | `zorphy/test/release/wire_capability_matrix_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory: the assertions landed before the
emitter correction, and the run that first passed them is recorded there.
