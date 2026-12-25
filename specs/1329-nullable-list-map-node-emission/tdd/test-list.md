# TDD Test List — 1329: nullable node elements in List/Map toWire

Feature: guard nullable NODE elements in `List`/`Map` `toWire` (mirroring the
existing `Set` path) so the generated library compiles under null-safety (#1329).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---------|-----------|--------|
| 1 | A `List<Node?>` element gets a per-element null check in `toWire` | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 2 | A `Map<String, Node?>` value gets a per-element null check in `toWire` | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 3 | A generated `List<Node?>?` / `Map<String, Node?>?` `toWire` compiles under null-safety | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 4 | `Set` and non-nullable `List`/`Map` emission stays byte-identical (no guard added) | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 5 | The `boundary_codec_emitter` slice stays 21/21 and the wire-capability matrix is unmodified | `zorphy/test/emission/boundary_codec_emitter/` + `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |

Full cycle evidence: `specs/1329-nullable-list-map-node-emission/tdd/cycle-log.md`.
