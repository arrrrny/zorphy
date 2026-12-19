# TDD Test List — 1187: typed wire codec tables

Feature: every Zorphy family root emits one typed wire codec table
(`<Root>WireCodecs`) over the `ZorphyWireCodecTable` contract, so a wire value
is classified by type name instead of by a chain of runtime checks, and an
unknown type name fails closed to `null`.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The table contract round-trips a registered value and exposes `typeNames`, `entryFor` and `typeNameOf` | `zorphy_annotation/test/wire_codec_table_test.dart` | DONE |
| 2 | An unknown type name, an unregistered value, a malformed wire and an empty table all fail closed to `null` | `zorphy_annotation/test/wire_codec_table_test.dart` | DONE |
| 3 | A match outside the table's type parameter fails closed instead of throwing (`encodeWire`) | `zorphy_annotation/test/wire_codec_table_test.dart` | DONE |
| 4 | The emitter emits the table shape per family root (intent, union, entity, generic leaf, local-node filter) | `zorphy/test/emission/wire_codec_table_emitter_test.dart` | DONE |
| 5 | Concrete leaves are walked depth-first in declaration order | `zorphy/test/emission/wire_codec_table_emitter_test.dart` | DONE |
| 6 | A re-rooted leaf emits no leaf-named table — only the family root emits | `zorphy/test/emission/wire_codec_table_emitter_test.dart` | DONE |
| 7 | The `<Root>WireCodecs` table name is reserved: a model class named like the table is refused by the composer's top-level collision check | `zorphy/test/emission/archetype_composer_test.dart` | DONE |
| 8 | The composed part compiles and executes: the table round-trips real values and answers `null` for an unknown type name and an unregistered value | `zorphy/test/runtime/wire_codec_table_evaluated_test.dart` | DONE |

## Not covered by a test, and why

- Cycle 7 is harness-only: the explicit `@Timeout(Duration(minutes: 3))` and the
  shared fixture future make the emitter test deterministic under `-j 2`
  contention. There is no behavior to falsify; the evidence is the suite
  completing inside the timeout (`tdd/cycle-log.md`, cycle 7).
