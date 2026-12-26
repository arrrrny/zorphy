# TDD Test List — 1366: emitter joins long `expected:` vs Dart 3.14 `dart format`

Feature: the shared-part builder must format generated parts at the consumer's
language version (not floored to 3.13), so a 3.11 consumer regenerating
`ui_node.zorphy.dart` gets the gate-clean (split) long `expected:` form
(arrrrny/zorphy#1366; corrects the #1358 floor which was the regression).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|----------|-----------|--------|
| 1 | A 3.11 consumer's long `expected:` is split and clean under the real SDK `dart format` at langver 3.11 | `zorphy/test/emission/issue_1366_emitter_format_test.dart` | DONE |
| 2 | `canonicalFormatVersion` returns the consumer langver (3.11→3.11, 3.12→3.12); 3.13+ unchanged | `zorphy/test/shared_part_builder_emission_test.dart` | DONE |
| 3 | The #1232 3.11 consumer gets the 3.11 fixed point, not the 3.13 join | `zorphy/test/emission/shared_part_builder_format_test.dart` | DONE |
| 4 | The #1358 3.11 consumer gets the 3.11-canonical split, not the 3.13 join | `zorphy/test/emission/issue_1358_emitter_format_test.dart` | DONE |
| 5 | The shared-part builder suite stays green | `zorphy/test/shared_part_builder_test.dart` + the above | DONE |