# TDD Test List — 584 (PR #585): the shared-part builder writes formatted Dart

Feature: the shared-part builder (`zorphySharedPartBuilder` in
`zorphy/lib/src/shared_part_builder.dart`) must write FORMATTED Dart, so the
emitted part is a fixed point of `DartFormatter` and a pure regeneration is a
byte-clean no-op against the committed part — no consumer needs a `dart format`
step after a generate. Companion to
`specs/584-shared-part-formatted-output/tdd/cycle-log.md`; RED→GREEN evidence
lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | The source the builder writes is a fixed point of `DartFormatter` (formatting it again changes nothing) | `zorphy/test/emission/shared_part_builder_format_test.dart` | DONE |
| 2 | A regeneration shows a non-empty git diff only until `dart format` runs — the bug #584 measured is gone | `zorphy/test/emission/shared_part_builder_format_test.dart` | DONE |

## Notes

- The test drives the REAL builder over a fixture library and asserts the
  write-boundary output is a formatter fixed point, which is the property the
  issue asks for (regeneration is a no-op).
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.