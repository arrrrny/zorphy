# TDD Test List — 1076: `@ZorphyMock` follow-up findings

Feature: the `@ZorphyMock` lowering carried four findings from the orphaned
review of #1074 that could not land on the closed PR: the mock seeder's `Set`
branch dropped its depth expression, a non-literal example aborted library
resolution, collection examples were not lowered recursively, and the sources
#1074 changed had no mirrored tests.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The `Set<T>` seed forwards `depthExpression`, so `samplePatch()` compiles | `zorphy/test/emission/mock_fixture_emitter_test.dart` | DONE |
| 2 | A non-literal `@ZorphyMock(example:)` (e.g. an enum value) is reported and dropped instead of aborting resolution | `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` | DONE |
| 3 | List/set elements and map keys/values of a collection example are lowered recursively | `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart`, `zorphy/test/emission/mock_fixture_emitter_test.dart` | DONE |
| 4 | The #1074 sources have their mirrored tests (hint checker, `mockHint` on the field IR, hint lifting and ambiguity) | `zorphy/test/parser/hierarchy_resolver/node_reader_test.dart`, `zorphy/test/parser/archetype_parser_test.dart`, `zorphy/test/parser/polymorphic_ir_test.dart`, `zorphy/test/emission/archetype_composer_test.dart` | DONE |

## Not covered by a test, and why

- `Map<int, int>` examples: they surface a separate, pre-existing `fromWire`
  key-type defect; the executed fixture uses `Map<String, int>` so this fix is
  not measured through the key type (recorded in cycle-log Cycle 3).
