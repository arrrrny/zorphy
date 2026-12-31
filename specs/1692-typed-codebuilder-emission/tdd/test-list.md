---
feature: 1692-typed-codebuilder-emission
loop: outside-in
spec_criteria: 3
suite_baseline: green
---
# Test List — 1692: convert raw `Code(...)` residuals to typed `code_builder` AST

Backfilled from the landed fix (issue #1692, follow-up for PR #1659 / parent
#1580 criterion 1; cycles 1-3 in `tdd/cycle-log.md`). The RED/GREEN commands
and evidence live there.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | `towire_body.dart` line 70 `schemaVersion` write converted to typed `refer('map').index(literalString('schemaVersion')).assign(literalNum(...)).statement`; conversion guard holds the irreducible count at 4 and the ratchet at ≤ 270 | #1692 | unit | DONE | `zorphy/test/emission/raw_code_conversion_guard_test.dart` |
| R2 | `fromwire_body.dart` lines 208/275 converted (`declareVar('rawMap').assign(refer('raw'))`, typed `FieldViolation` invoke); line 32 left raw as measured formatting-drift (reverted); irreducible count holds at 24 | #1692 | unit | DONE | `zorphy/test/emission/raw_code_conversion_guard_test.dart` |
| R3 | `sections_a.dart` line 100 `principalKeyField` getter converted to `refer('principalKeyFields').property('single').returned.statement`; irreducible sites (85/140/191) named, count holds at 5 | #1692 | unit | DONE | `zorphy/test/emission/raw_code_conversion_guard_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | conversion guard GREEN at the irreducible counts (towire_body 4, fromwire_body 24, sections_a 5) with the ratchet ≤ 270 — the anti-regression net for every conversion | #1692 | unit | DONE | `zorphy/test/emission/raw_code_conversion_guard_test.dart` |
| N2 | paired `towire_body` emission tests green (incl. the schemaVersion-envelope case) — emitted output byte-identical | #1692 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart` |
| N3 | paired `fromwire_body` emission tests green — emitted output byte-identical | #1692 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/fromwire_body_test.dart` |
| N4 | paired `sections_a` emission tests green (19 incl. keyDigestOf) — emitted output byte-identical | #1692 | unit | DONE | `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart` |
| N5 | boundary goldens byte-identical (32/32) and entity/value descriptor goldens byte-identical (21/21) — the oracle that the typed conversions emit unchanged | #1692 | unit | DONE | `zorphy/test/golden/boundary_codec_golden_test.dart` |