---
feature: 1692-typed-codebuilder-emission
loop: outside-in
spec_criteria: 4
suite_baseline: green
---
# Test List — 1692: convert convertible raw `Code(...)` emission residuals to typed `code_builder` AST

Backfilled (issue #392, scope B). RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `towire_body.dart` emits the baked schemaVersion envelope write through typed `code_builder` nodes (`map['schemaVersion'] = <n>;`), and a declared `schemaVersion` field still suppresses the envelope at schemaVersion > 1 | #1692 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart` |
| A2 | `fromwire_body.dart` emits the plain `var rawMap = raw;` else-arm and the typed `ignored_field` `FieldViolation` through typed `code_builder` nodes; a declared schemaVersion field keeps the plain alias | #1692 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/fromwire_body_test.dart` |
| A3 | `sections_a.dart` emits the single-key `principalKeyField` getter body as the typed `principalKeyFields.single` return | #1692 | unit | DONE | `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart` |
| A4 | the converted emission stays byte-identical to the pinned boundary and descriptor goldens | #1692 | unit | DONE | `zorphy/test/golden/boundary_codec_golden_test.dart`, `zorphy/test/golden/entity_and_value_golden_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the raw `Code(` count in each converted residual file equals its irreducible set — `towire_body.dart` = 4, `fromwire_body.dart` = 24, `sections_a.dart` = 5 — so a returning raw template and a skipped conversion both fail | #1692 | unit | DONE | `zorphy/test/emission/raw_code_conversion_guard_test.dart` |
| N2 | the residual raw `Code(` ratchet stays at or below 270 | #1692 | unit | DONE | `zorphy/test/emission/raw_code_ratchet_test.dart` |
| N3 | the paired emitter test files for the touched emitters stay green | #1692 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart`, `zorphy/test/emission/boundary_codec_emitter/fromwire_body_test.dart`, `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart` |

## Out of scope

- Converting the irreducible/deferred raw `Code(` sites named per file in
  `zorphy/test/emission/raw_code_conversion_guard_test.dart` (runtime-interpolated
  strings, String-seam/helper contracts in unnamed files, `Parameter.defaultTo`,
  formatting-drift blocks).

## Verification commands

- Guard + paired suites: `cd zorphy && dart test -j 2 test/emission/raw_code_conversion_guard_test.dart test/emission/raw_code_ratchet_test.dart test/emission/boundary_codec_emitter/towire_body_test.dart test/emission/boundary_codec_emitter/fromwire_body_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart`
- Goldens: `cd zorphy && dart test -j 2 test/golden/boundary_codec_golden_test.dart test/golden/entity_and_value_golden_test.dart`
