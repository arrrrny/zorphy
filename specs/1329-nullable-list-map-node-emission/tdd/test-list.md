---
feature: 1329-nullable-list-map-node-emission
branch: fix/issue-1329
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: fca27559
updated_at: fca27559
suite_baseline: green
---
# Test List — 1329: nullable node elements in List/Map `toWire` (mirror Set)

Backfilled brownfield (issue #392, scope B). The boundary-codec emitter emitted a
nullable NODE element in a `List`/`Map` `toWire` without a null check
(`e.toWire(...)` on a `Node?` receiver), so the generated library failed to
compile under null-safety. The fix guards the element per element
(`e == null ? null : e.toWire(...)`) in the List/Map paths only, leaving the
`Set` emission and all non-nullable output unchanged.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `List<Node?>` element gets a per-element null check in `toWire` | #1329 | example | DONE | `test/emission/boundary_codec_emitter/encode_test.dart` |
| A2 | `Map<String, Node?>` value gets a per-element null check in `toWire` | #1329 | example | DONE | `test/emission/boundary_codec_emitter/encode_test.dart` |
| A3 | a generated `List<Node?>?` / `Map<String, Node?>?` `toWire` compiles under null-safety | #1329 | example | DONE | `test/emission/boundary_codec_emitter/encode_test.dart` |
| A4 | `Set` and non-nullable List/Map emission unchanged (no regression) | #1329 | characterization | DONE | `test/emission/boundary_codec_emitter/encode_test.dart` + the `boundary_codec_emitter` slice (21/21) |
| A5 | wire-capability matrix unmodified by the fix (same 8-pass/6-fail as pristine emitter) | #1329 | example | BASELINE | `zorphy/test/release/wire_capability_matrix_test.dart` |

## Out of scope

- `Set` element emission (deliberately not routed through the new guard).
- Non-nullable List/Map element emission (unchanged, byte-identical).

## Verification commands

- Single test: `dart test test/emission/boundary_codec_emitter/encode_test.dart`
- Slice: `dart test test/emission/boundary_codec_emitter/`
- Matrix: `dart test test/release/wire_capability_matrix_test.dart`