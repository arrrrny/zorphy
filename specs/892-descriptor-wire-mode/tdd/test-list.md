# TDD Test List — 892: descriptor `fromWire` forwards the wire mode

Feature: the `ZorphyEntityDescriptor` seam accepts a `ZorphyWireMode` and
forwards it to the generated static decoder. Tolerant is the default (an unknown
key is ignored); strict rejects an unknown key; `migrateWire` runs before the
strict key check, so a migrated payload is judged in its post-migration shape.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | An interface-typed `ZorphyEntityDescriptor<_Entity>` exposes `fromWire(raw, mode:)` and compiles through the base type, not a concrete double's own member | `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` (`entity descriptor preserves its generic runtime contract`) | DONE |
| 2 | Tolerant is the default: `fromWire` without a mode accepts an unknown key | `zorphy/test/emission/entity_descriptor_test.dart` (`<label> tolerant (default) accepts an unknown key`) and `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` | DONE |
| 3 | Strict rejects an unknown key instead of silently accepting the drift | `zorphy/test/emission/entity_descriptor_test.dart` (`<label> strict rejects an unknown key`) | DONE |
| 4 | The EMITTED descriptor declares `ZorphyWireMode mode = ZorphyWireMode.tolerant` and forwards it to the generated static decoder | `zorphy/test/runtime/entity_descriptor_generator_test.dart` (`fromWire forwards the wire mode to the static decoder`) | DONE |
| 5 | The public wire-mode vocabulary and its order are pinned, so a reordering cannot land silently | `zorphy/test/runtime/wire_mode_evaluated_test.dart` (`wire modes preserve their public vocabulary and order`) | DONE |

## Not in this PR (named, not silently dropped)

- **the migrate-then-check ORDER is not asserted.** The cycle log describes
  `migrateWire` running before the strict key check, but the suite only proves
  the seam HAS a `migrateWire` (`entity_descriptor_evaluated_test.dart:20`,
  `expect(descriptor.migrateWire, isNotNull)`) and that an upcaster chain
  decodes a v1 payload (`zorphy/test/enterprise/schema_migration_upcaster_test.dart`).
  No test feeds a payload that a migration FIXES into `mode: strict` and
  observes acceptance, so the ordering could invert without a red. That is a
  test gap, not a code claim: filed as a follow-up rather than asserted here.
- **A third mode.** The enum carries the two modes the emission path needs;
  adding a lenient/lenient-strict hybrid was out of scope, which is why the
  base-compat double in `zorphy/test/runtime/entity_descriptor_base_compat_test.dart`
  defaults to `tolerant` — there is no `lenient` member.
- **Forwarding onto `toWire`.** Only decoding takes a mode; encoding has one
  shape, so no paired parameter was added.
