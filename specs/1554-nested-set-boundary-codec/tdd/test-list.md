---
feature: 1554-nested-set-boundary-codec
loop: outside-in
spec_criteria: 1
suite_baseline: green
---
# Test List — 1554: nested `Set<T>` in the boundary codec

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | nested-`Set` boundary fields (`List<Set<Duration>>`, `List<Set<Uri>>`, `List<Set<Uint8List>>`, `List<Set<Child>>`, `Map<String, Set<…>>`, generic `List<Set<T>>`) emit pure-JSON wire output and round-trip through real emitted boundary code | #1554 | unit | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | the encode walk threads `known`/`wireTypes`/`typeParams` through `_wireExpression` → `_encodeElement` → `_encodeListMapElement` and runs the full element conversion switch for nested-set elements | #1554 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart`, `zorphy/test/emission/boundary_codec_emitter/towire_body_test.dart` |
| N2 | the decode walk threads the same classification into `_nestedSetDecode`, so a nested `Set<Child>` decodes through `Child.fromWire` instead of a reified cast | #1554 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/decode_collections_test.dart`, `zorphy/test/emission/boundary_codec_emitter/decode_test.dart` |
| N3 | the emitted boundary field code keeps its golden output for the changed emitter parts | #1554 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/boundary_field_test.dart` |
