# TDD Test List — 1692: convert raw `Code(...)` residuals to typed `code_builder` AST

Feature: the increment converts the convertible raw `Code(` residuals in the
named emission files (`towire_body.dart`, `fromwire_body.dart`,
`entity_descriptor_generator/sections_a.dart`) to typed `code_builder` 4.13.0
nodes while keeping the emitted output byte-identical — the boundary/descriptor
goldens are the oracle. Irreducible sites (runtime-interpolated strings,
String-seam/helper contracts in unnamed files, `Parameter.defaultTo`,
formatting-drift blocks) stay and are named per file in
`zorphy/test/emission/raw_code_conversion_guard_test.dart`.

Companion to `specs/1692-typed-codebuilder-emission/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test | Status |
|---|----------|------|--------|
| 1 | The migration guard pins the irreducible remaining count per emission file — `towire_body.dart` 4, `fromwire_body.dart` 24, `sections_a.dart` 5 — and fails when a file's raw `Code(` count drifts off target | `zorphy/test/emission/raw_code_conversion_guard_test.dart` | DONE |
| 2 | The total raw `Code(` residual ratchet stays ≤ 270 across the conversion set | `zorphy/test/emission/raw_code_ratchet_test.dart` | DONE |
| 3 | `towire_body.dart` line 70 converts to a typed `map['schemaVersion']` write and the paired `towire_body` tests stay green, incl. "schemaVersion > 1 with no declared field writes the envelope" | `zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart` | DONE |
| 4 | `fromwire_body.dart` lines 208/275 convert to typed nodes and the paired `fromwire_body` tests stay green; line 32 stays raw after the formatting-drift revert | `zorphy/test/emission/boundary_codec_emitter/fromwire_body_test.dart` | DONE |
| 5 | `sections_a.dart` line 100 (`principalKeyField` getter) converts and all 19 paired `sections_a` tests stay green, incl. `keyDigestOf` and the `_descriptorSectionsA` body test | `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart` | DONE |
| 6 | The boundary codec goldens stay byte-identical (32/32) after the towire_body/fromwire_body conversions, incl. the schemaVersion-envelope golden and the "acceptance: zero toggles, code_builder only" checks | `zorphy/test/golden/boundary_codec_golden_test.dart` | DONE |
| 7 | The descriptor goldens stay byte-identical (21/21) after the sections_a conversion | `zorphy/test/golden/entity_and_value_golden_test.dart` | DONE |

## Notes

- The conversion keeps emitted output byte-identical (boundary/descriptor goldens
  are the oracle); irreducible sites stay and are named per file in the guard.
- The fromwire_body line-32 dispatch-tag conversion was reverted after the
  boundary golden showed emitted drift (`final  Object?  tag = raw  [\n'kind'\n];`
  from `declareFinal`-with-type / multiline `index()`), so it stays the raw
  template — a formatting-drift deferral, not API absence. The cycle log records
  the target correction 23→24 (line 190 is the multi-line envelope template,
  irreducible) — a corrected target, not a weakened assertion.
- Verified locally with the cycle log's own commands (`cd zorphy && dart test
  -j 2 <named files>`), not a repo-wide run.