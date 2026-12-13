# TDD Test List — 1076: review findings on PR #1074

Feature: the four findings the code review posted on `arrrrny/zorphy#1074`
after it merged had no owner. Three are behaviour fixes in the mock seed
pipeline, one is the mirrored-test backfill AGENTS.md rule 9 requires for the
sources that PR changed.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `Set<T>` seeds forward the caller's depth expression, so `samplePatch()` never names an unbound `depth` | `zorphy/test/emission/mock_fixture_emitter_test.dart` | DONE |
| 2 | `@ZorphyMock(example:)` lowers scalar, list, set, map and nested constants to Dart literals | `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` | DONE |
| 3 | A non-literal example (an enum constant) never aborts resolution; a usable preset survives and the example is dropped | `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` | DONE |
| 4 | A collection holding one non-literal element drops the whole example instead of seeding holes | `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` | DONE |
| 5 | `node_reader.dart` mirrors: wire name, redaction, mock hint on both declaration forms, enum element types, computed-getter exclusion, declared interfaces | `zorphy/test/parser/hierarchy_resolver/node_reader_test.dart` | DONE |
| 6 | `resolved_phases.dart` mirrors: the `_mockHint` lowering and refusal paths | `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` | DONE |
| 7 | `mock_fixture_emitter.dart` mirrors: every collection branch forwards the depth expression | `zorphy/test/emission/mock_fixture_emitter_test.dart` | DONE |
| 8 | Existing mirrors updated: `zorphyMockChecker` matches the annotation; `ZorphyFieldIr.mockHint` is carried; the composer lifts hints and drops ambiguous ones | `zorphy/test/parser/archetype_parser_test.dart`, `zorphy/test/parser/polymorphic_ir_test.dart`, `zorphy/test/emission/archetype_composer_test.dart` | DONE |

## Not covered by a test, and why

- The wire-capability matrix is unchanged: no field KIND was added, and the
  mock seeder path is the only path these fixes touch (its Set row already
  exists in `zorphy/test/release/wire_capability_matrix_test.dart`).
