# TDD Test List — 542: schemaVersion envelope + migrateWire upcaster on ZorphyEntityDescriptor<T>

Feature: add an integer `schemaVersion` envelope (default `1`) and an optional
`migrateWire` upcaster to `ZorphyEntityDescriptor<T>`; read `schemaVersion` /
`migrateWireName` off `@ZorphyEntity` through the parser and IR; emit both on
the generated `_<Entity>Descriptor`; and teach the boundary codec to stamp
`schemaVersion` on `toWire()` (when `> 1`) and to run the upcaster on
`fromWire()` when the persisted version is older — without mutating the input
map and stripping `schemaVersion` before strict/tolerant field decoding.
Companion to `specs/542-schema-version-envelope-migrate-wire/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | `fromWire` runs `migrateWire` to upgrade an older persisted payload before field decoding | `zorphy/test/enterprise/schema_migration_upcaster_test.dart` | DONE |
| 2 | `toWire` stamps `schemaVersion` when `> 1` and `fromWire` rejects a non-int / future version with a `/schemaVersion` violation | `zorphy/test/golden/boundary_codec_golden_test.dart` | DONE |
| 3 | The generated `_<Entity>Descriptor` exposes `schemaVersion` and `migrateWire` | `zorphy/test/runtime/entity_descriptor_generator_test.dart`, `zorphy/test/runtime/entity_descriptor_evaluated_test.dart`, `zorphy/test/emission/entity_descriptor_test.dart` | DONE |
| 4 | The wire-capability matrix rows for the affected field kinds stay green | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |

## Notes

- The RED is the upcaster assertion against the base (unfixed) emitter, which
  decodes the v1 payload directly (and the required-positional draft that did
  not compile).
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.