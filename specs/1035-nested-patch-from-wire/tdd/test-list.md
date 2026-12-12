# TDD Test List — 1035: nested Zorphy fields on the patch wire

Issue: `arrrrny/zorphy#1035` — a generated `<Entity>Patch.fromWire` cannot
decode a field whose type is another Zorphy node: it reads the nested wire map
through `ZorphyPatchWire.as<T>` (an `is`-test expecting an already-constructed
instance) instead of the nested type's own `fromWire`.

Feature: the polymorphic patch emitter treats a Zorphy node as a recursive wire
kind on both paths, so a patch field whose type is a node (scalar, nullable, or
inside a collection) encodes through `toWire` and decodes through `fromWire`,
re-pathing the nested decode's violations under the field pointer.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A node-typed patch field decodes through its own `fromWire`, with violations re-pathed under the field pointer | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | COMPLETE |
| 2 | A node-typed patch field encodes through its own `toWire` | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | COMPLETE |
| 3 | A node element inside a `List` decodes element-wise through `fromWire` and encodes through `toWire` | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | COMPLETE |
| 4 | Without a node set the emitter keeps the atomic-instance `as<T>` read (golden callers unchanged) | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | COMPLETE |
| 5 | `ParentPatch.fromWire(parent.toWire())` succeeds and the nested field is decoded (the issue's repro) | `zorphy/test/runtime/nested_patch_wire_evaluated_test.dart` | COMPLETE |
| 6 | Patch `toWire` → JSON hop → `fromWire` → `apply` round-trips a nested field and a nested collection element | `zorphy/test/runtime/nested_patch_wire_evaluated_test.dart` | COMPLETE |
| 7 | A corrupt nested map is a re-pathed `FieldViolation` (`/child/sku`), never a cast error | `zorphy/test/runtime/nested_patch_wire_evaluated_test.dart` | COMPLETE |
| 8 | The wire capability matrix records the nested-entity patch cell as Enforced and executes it | `zorphy/test/release/wire_capability_matrix_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory.
