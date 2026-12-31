# TDD Test List — 1667: descriptor emits the hidden bare `Field`, which a zuraffa_core-only parent cannot resolve

Feature: the zorphy descriptor emitter emits the transparent alias
`ZorphyDescriptorField<T, V>` (a `typedef` for the hidden `Field<T, V>`) instead
of the bare `Field<T, V>` name into generated `.zorphy.dart` parts, so a library
whose parent imports only `package:zuraffa_core/zuraffa_core.dart` — whose barrel
re-exports `zorphy_annotation` with `hide Field` (issue #2618) — can resolve the
generated descriptor types. The alias is the same type, so this is non-breaking.

Companion to `specs/1667-descriptor-field-alias/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test | Status |
|---|----------|------|--------|
| 1 | The emitter emits `ZorphyDescriptorField<...>` at every descriptor field site (fields / principalKeyFields / principalKeyField / fieldByPath / `_descriptorByPointer` / `_descriptorAllFields` / the runtime field-entry constructors), never the bare hidden `Field` | `zorphy/test/emission/entity_descriptor_generator_test.dart` — group `descriptor field name survives a hide-Field barrel (#1667)`, test `emits ZorphyDescriptorField, never the bare hidden Field` | DONE |
| 2 | The fixed emitter's real build_runner output compiles under a hide-Field barrel — the issue's exact scenario (a parent importing only `zuraffa_core`) | `zorphy/test/emission/entity_descriptor_generator_test.dart` — the #1667 group renders and compiles under the barrel | DONE |
| 3 | The descriptor slices stay green with the alias: sections_a/sections_b/composite-principal-key/emission/runtime e2e | `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart`, `sections_b_test.dart`, `zorphy/test/emission/composite_principal_key_test.dart`, `zorphy/test/runtime/entity_descriptor_generator_test.dart`, `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` | DONE |
| 4 | The generated descriptor round-trips under AOT through the real build_runner output | `zorphy/test/emission/entity_descriptor_test.dart` | DONE |
| 5 | `zorphy_annotation` exposes the `ZorphyDescriptorField<TEntity, TValue>` typedef (identical to `Field`) via the barrel, and `zorphy/api.txt` / `zorphy_annotation/api.txt` are regenerated for it | `zorphy_annotation/lib/src/query/field.dart` (typedef) + regenerated `api.txt` goldens | DONE |

## Notes

- The fix is non-breaking: `ZorphyDescriptorField` is a `typedef` for the
  identical `Field<TEntity, TValue>`, so every existing generated surface keeps
  its type; only the emitted name changes to one the `hide Field` barrel does
  not touch.
- The composite-principal-key test sites carry deferred WORKAROUND markers for
  issue #1682 (a separate, pre-existing misfire, fixed upstream by #1659) —
  unrelated to this fix and not relaxed here.