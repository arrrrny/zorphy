# TDD Test List — 1187: typed wire codec tables

Feature: one `ZorphyWireCodecTable` per family root, emitted into the shared
`.zorphy.dart` part, over a fail-closed lookup contract shared by
`zorphy_annotation` and the generator.

Backfill: derived from `tdd/cycle-log.md` (recorded 2026-12-19); every
behaviour below was driven red before green there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The annotation table round-trips a registered entry and fails closed to null for an unknown type name, an unregistered value, a malformed wire and an empty table | `zorphy_annotation/test/wire_codec_table_test.dart` | COMPLETE |
| 2 | `encodeWire` throws on a match outside the table's type instead of mis-encoding it | `zorphy_annotation/test/wire_codec_table_test.dart` | COMPLETE |
| 3 | The emitter writes one table per family ROOT, with the expected shape per family kind (intent, union, entity, generic leaf, local-node filter) | `zorphy/test/emission/wire_codec_table_emitter_test.dart` | COMPLETE |
| 4 | `_concreteLeaves` walks breadth-first, so a nested leaf is not re-rooted | `zorphy/test/emission/wire_codec_table_emitter_test.dart` | COMPLETE |
| 5 | A re-rooted leaf emits no leaf-named table, and a model class named `<Root>WireCodecs` is refused at composition | `zorphy/test/emission/archetype_composer_test.dart` | COMPLETE |
| 6 | The composed part compiles and the table round-trips a real generated `toWire()`/`fromWire()` pair, answering null at runtime for an unknown name and an unregistered value | `zorphy/test/emission/wire_codec_table_evaluated_test.dart` (moved from `test/runtime/` by the 2026-12-19 base repair: it spawns `dart run`, and the fast mutation scope must stay spawn-free) | COMPLETE |
