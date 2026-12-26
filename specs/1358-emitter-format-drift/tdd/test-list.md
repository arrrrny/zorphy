# TDD Test List — 1358: emitter output not dart-format clean

Feature: the shared-part builder must emit the repo's `dart format` canonical
(so a 3.11 consumer regenerating `ui_node.zorphy.dart` gets a byte-clean part)
by formatting at `max(consumer, 3.13)` — the emitted part is a fixed point of
the repo formatter (arrrrny/zorphy#1358).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | A 3.11 consumer receives the repo-canonical split form, not the collapsed 3.11 pub form | `zorphy/test/emission/issue_1358_emitter_format_test.dart` | DONE |
| 2 | The builder's format-version choice is pinned (`max(consumer, 3.13)`) | `zorphy/test/shared_part_builder_emission_test.dart` | DONE |
| 3 | The #1232 format case still passes with repo-canonical output valid at 3.11 | `zorphy/test/emission/shared_part_builder_format_test.dart` | DONE |
| 4 | The shared-part builder suite stays green (37 tests) | `zorphy/test/shared_part_builder_test.dart` + `zorphy/test/shared_part_builder_emission_test.dart` | DONE |