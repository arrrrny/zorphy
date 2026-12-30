---
feature: 1451-cross-emitter-parity
loop: outside-in
spec_criteria: 6
suite_baseline: red
---
# Test List — 1451: cross-emitter parity gaps

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| O1 | boundary codec collection decode preserves nested-set nullable enums and threads `unknownEnumValue` / `mode` / `maxDepth` | #1451 | unit | DONE | `zorphy/test/emission/issue_1451_collections_test.dart` |
| O2 | corruptMaps targets the wire key, `Map<Enum, V>` seeds non-empty, and mock seeding matches the emitted matrix | #1451 | unit | DONE | `zorphy/test/emission/issue_1451_parity_test.dart` |
| O3 | intent emitter omits null keys (`includeIfNull`) and `copyWith` sentinel widens nullable interfaces without touching type-parameter fields | #1451, #1387 | unit | DONE | `zorphy/test/emission/issue_1451_parity_test.dart` |
| O4 | patch emitter Set encode is null-safe and sorted, and the capability matrix compiles end to end | #1451 | unit | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |
| O5 | wire codec table decode preserves violations and threads `mode` / `maxDepth` | #1451 | unit | DONE | `zorphy/test/emission/wire_codec_table_emitter_test.dart` |
| O6 | qualified enum fallback identity matches the complete resolved enum in the boundary, patch and collection paths | #1451 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/decode_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `NameType` keeps the resolved name and type metadata used by the parity emitters | #1451 | unit | DONE | `zorphy/test/common/name_type_test.dart` |
| N2 | boundary decode collections handle the qualified nullable enum fallback (`p.ProbeTier`) and map keys | #1451 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/decode_collections_test.dart` |
| N3 | patch wire stages encode nullable Set fields without a cascade and keep the qualified enum fallback | #1451 | unit | DONE | `zorphy/test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart` |
| N4 | polymorphic patch helpers carry the shared wire-stage and method-helper shape | #1451 | unit | DONE | `zorphy/test/emission/polymorphic_patch_emitter/wire_stage_test.dart` |
| N5 | mock fixture default seeds cover enum-keyed maps and wire-name maps | #1451 | unit | DONE | `zorphy/test/emission/mock_fixture_emitter/default_seeds_test.dart` |
| N6 | `zorphy_annotation` wire codec table and patch wire expose the new decode/encode entries | #1451 | unit | DONE | `zorphy_annotation/test/wire_codec_table_test.dart` |
