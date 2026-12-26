# TDD Test List — 1329: nullable node elements in List/Map toWire (mirror Set)

Feature: the boundary-codec emitter emitted a nullable NODE element in a
`List`/`Map` `toWire` without a null check (`e.toWire(...)` on a `Node?`
receiver), so the generated library failed to compile under null-safety. The
fix guards the element per element (`e == null ? null : e.toWire(...)`) in the
List/Map paths only, leaving the `Set` emission and all non-nullable output
unchanged.

Every command was run from the `zorphy/` package directory. The RED/GREEN
evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A `List<Node?>` element gets a per-element null check in toWire | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 2 | A `Map<String, Node?>` value gets a per-element null check in toWire | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 3 | A generated `List<Node?>?` / `Map<String, Node?>?` toWire compiles under null-safety | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 4 | The `Set` case still calls the unguarded element path (unchanged emission) | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 5 | Non-nullable List/Map elements skip the guard (byte-identical emission) | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` | DONE |
| 6 | The wire-capability matrix shows no delta from the fix | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |