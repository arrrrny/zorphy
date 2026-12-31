---
feature: 1555-nullable-enum-collections
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1555: nullable enum elements in collections

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `List<Enum?>` collection decode strips the nullable suffix before emitting `enumByName` and keeps null short-circuiting | #1555 | unit/integration | DONE | `zorphy/test/emission/boundary_codec_emitter/decode_collections_test.dart`, `zorphy/test/release/wire_capability_matrix_test.dart` |
| A2 | `Map<String, Enum?>` uses the bare enum type and values receiver, without changing non-nullable enum behavior | #1555 | unit/integration | DONE | `zorphy/test/emission/boundary_codec_emitter/decode_collections_test.dart`, `zorphy/test/release/wire_capability_matrix_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | emitted nullable enum collection decode is paired with the bare enum generic argument and `.values` receiver | #1555 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/decode_collections_test.dart` |
| N2 | nullable enum list/map fixtures compile and decode null plus named enum values end-to-end | #1555 | integration | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |

## Out of scope

- A repository-wide enum emitter rewrite; the fix is confined to collection element decoding.
- Full suite; the merge gate owns the complete run.

## Verification commands

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter/decode_collections_test.dart test/release/wire_capability_matrix_test.dart --name 1555`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
