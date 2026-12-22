# TDD Test List — 1274: reflection-free patchFromWire and keyDigestFromKey on the descriptor

Every row below is a behavior the cycle log records RED-then-GREEN; the failing
command and output live in `tdd/cycle-log.md`.

- Source: `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` (capability
  interfaces + extension dispatch)
- Source: `zorphy/lib/src/emission/entity_descriptor_generator.dart` (+ its
  `sections_a` / `sections_b` parts — the emitted members and implements
  clauses)
- Tests: `zorphy_annotation/test/zorphy_entity_descriptor_test.dart`,
  `zorphy_annotation/test/legacy_part_compat_test.dart`,
  `zorphy/test/emission/entity_descriptor_generator_test.dart`,
  `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart`,
  `zorphy/test/emission/entity_descriptor_generator/sections_b_test.dart`,
  `zorphy/test/emission/entity_descriptor_test.dart`

## Cycles → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | `patchFromWire` dispatches to a capable descriptor through the base `ZorphyEntityDescriptor` type, mode included | `zorphy_entity_descriptor_test.dart` › `patchFromWire dispatches to a capable descriptor through the base type` | DONE |
| 2 | `keyDigestFromMap` dispatches through the base type | `zorphy_entity_descriptor_test.dart` › `keyDigestFromMap dispatches to a capable descriptor through the base type` | DONE |
| 3 | `keyDigestOf` dispatches on the single-key and composite-key families | `zorphy_entity_descriptor_test.dart` › `keyDigestOf dispatches on the single-key family` / `…composite-key family` | DONE |
| 4 | A legacy descriptor without the capability throws a named `UnsupportedError` naming the member and the regeneration path | `zorphy_entity_descriptor_test.dart` › `a legacy descriptor without the capability throws UnsupportedError` / `the error names the missing member…` | DONE |
| 5 | A pre-capability generated part still compiles (acceptance criterion 3) | `legacy_part_compat_test.dart` › `a pre-capability descriptor part still compiles and instantiates` | DONE |
| 6 | The emitter emits the capability `implements` clauses for single- and composite-key descriptors, and none for a value | `entity_descriptor_generator_test.dart` › `capability implements (#1274)` group | DONE |
| 7 | `keyDigestOf` emits one `_keySegment` per component, in declaration order | `sections_a_test.dart` › `keyDigestOf` group | DONE |
| 8 | `patchFromWire` delegates to the patch static and folds to `ZorphyPatch<T>`; `keyDigestFromMap` validates via `decodeKey` and formats via `_keySegment` | `sections_b_test.dart` › `patchFromWire + keyDigestFromMap (#1274)` group | DONE |
| 9 | Acceptance criterion 1: the descriptor's `patchFromWire` decodes `patch.toWire()` identically to `<Entity>Patch.fromWire` (happy, corrupt, strict mode) over the REAL build output under AOT | `entity_descriptor_test.dart` › `descriptor.patchFromWire and keyDigestFromMap match the concrete seams (issue #1274)` | DONE |
| 10 | Acceptance criterion 2: `keyDigestFromMap(encodeKey(entity)) == keyDigest(entity)` byte-for-byte, single + composite incl. nullable component; `keyDigestOf` parity | same probe | DONE |
