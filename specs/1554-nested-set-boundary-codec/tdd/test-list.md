# TDD Test List — 1554: nested `Set<T>` in the boundary codec

Feature: the boundary codec handles nested `Set` elements (`List<Set<Child>>`,
`Map<String, Set<…>>`, `Box.setLists: List<Set<T>>`) by threading
`known`/`wireTypes`/`typeParams` through encode and decode and running the full
element-conversion switch (duration/uint8List/uri/node/patch/typeParam), so
nested sets round-trip as pure JSON instead of emitting raw objects or failing
a reified cast. RED evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The wire capability matrix encodes/decodes `List<Set<Duration>>` / `List<Set<Uri>>` / `List<Set<Uint8List>>` / `List<Set<Child>>` / `Map<String, Set<…>>` and `Box.setLists: List<Set<T>>` as pure JSON with a full round trip | `zorphy/test/release/wire_capability_matrix_test.dart` | COMPLETE |
| 2 | The four pair tests for the changed sources (encode/towire_body/decode_collections/decode) plus the mirror stay green | `zorphy/test/emission/boundary_codec_*_test.dart` (per cycle-log blast radius) | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: cycle 1 RED — the matrix row failed with the generated
boundary program exiting 255 (`JsonUnsupportedObjectError` from the nested-set
encode falling to `_ => null`); cycle 2 GREEN (+1 on the matrix row, +14 full
matrix, +34 blast radius).

## Not in this PR (named, not silently dropped)

- Full suite — deferred to the merge gate; the cycle-log records the sliced
  runs and clean analyze/format on the four lib files.