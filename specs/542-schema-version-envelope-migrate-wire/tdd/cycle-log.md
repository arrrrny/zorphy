# TDD Cycle Log — 542: schemaVersion envelope + migrateWire upcaster on ZorphyEntityDescriptor<T>

Scope: `zorphy_annotation/lib/src/archetypes.dart`,
`zorphy_annotation/lib/src/zorphy_entity_descriptor.dart`,
`zorphy/lib/src/parser/archetype_parser.dart`,
`zorphy/lib/src/parser/hierarchy_resolver.dart`,
`zorphy/lib/src/parser/polymorphic_ir.dart`,
`zorphy/lib/src/emission/entity_descriptor_generator.dart`,
`zorphy/lib/src/emission/boundary_codec_emitter.dart`.

The feature adds an integer `schemaVersion` envelope (default `1`) and an
optional `migrateWire` upcaster to `ZorphyEntityDescriptor<T>`, reads
`schemaVersion` / `migrateWireName` off `@ZorphyEntity` through the parser and
IR, emits both on the generated `_<Entity>Descriptor`, and teaches the boundary
codec to stamp `schemaVersion` on `toWire()` (when `> 1`) and to run the
upcaster on `fromWire()` when the persisted version is older — without mutating
the input map and stripping `schemaVersion` before strict/tolerant decoding.

## Cycle 1 — RED: the upcaster contract fails against the unfixed emitter

The new behavioral test `test/enterprise/schema_migration_upcaster_test.dart`
encodes the upcaster contract (`Customer.fromWire(v1Payload)` upgrades a v1
payload to the current schema before field decoding). Run against the base
(unfixed) `boundary_codec_emitter.dart`, the generated `fromWire` does not run
any upcaster and the migration assertion fails; the first draft of the emitter
additionally emitted `migrateWire` as a required positional parameter, so the
probe did not even compile.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/enterprise/schema_migration_upcaster_test.dart
```

  → `00:00 +0 -1: Some tests failed.` against the base (unfixed) emitter — the
generated `fromWire` decodes the v1 payload directly and the migrated-field
expectation fails:

```text
00:00 +0: migrateWire upcaster upgrades a v1 payload before decoding (#542)
00:00 +0 -1: migrateWire upcaster upgrades a v1 payload before decoding (#542) [E]
  Expected: 'Ada'
    Actual: <decoded v1 raw field without the upcaster applied>
```

The compile failure of the required-positional draft shows the same gap from the
emitter side:

```text
Error: Required positional parameter 'migrateWire' must be provided.
  Customer.fromWire(v1Payload)
```

## Cycle 2 — GREEN: the emitter runs the upcaster and stamps the envelope

After the emitter emits `schemaVersion` + `migrateWire` and `fromWire` runs the
upcaster for an older persisted version (then strips `schemaVersion`), the same
command goes green, together with the golden and descriptor suites the change
touches:

```bash
dart test -j 2 test/enterprise/schema_migration_upcaster_test.dart test/golden/boundary_codec_golden_test.dart test/runtime/entity_descriptor_evaluated_test.dart test/runtime/entity_descriptor_generator_test.dart test/emission/entity_descriptor_test.dart test/release/wire_capability_matrix_test.dart
```

  → `01:07 +97: All tests passed!`