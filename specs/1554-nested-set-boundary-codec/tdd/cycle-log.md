# TDD Cycle Log — 1554: nested `Set<T>` in the boundary codec

Scope: `zorphy/lib/src/emission/boundary_codec_emitter/encode.dart` (the
nested-`Set` `_encodeElement` conversion switch), `towire_body.dart` (threading
the classification through the emit walk), `decode_collections.dart` (the
nested-`Set` `_nestedSetDecode`), `decode.dart` (threading the classification
through the decode walk), and
`zorphy/test/release/wire_capability_matrix_test.dart` (the matrix rows).

Root cause: the boundary emitter's nested-`Set` element case classified the
inner element without the field's known/wire types, so a `Set<Child>` inner was
not recognized as a node and fell to `_ => null`, emitting raw JSON objects.
Encoding a `List<Set<Child>>` therefore threw `JsonUnsupportedObjectError`. The
decoder had the mirror gap: a nested `Set<Child>` decoded through a reified
cast that fails on a JSON map. The fix threads `known`/`wireTypes` through both
walks and runs the full element-conversion switch (duration, uint8List, uri,
node, patch, typeParam) for nested-set elements, matching the recursive patch
emitter which already handled every shape.

## Cycle 1 — RED: a nested `Set` boundary field does not round-trip

`zorphy/test/release/wire_capability_matrix_test.dart` grows a
`List<Set<Duration>>` / `List<Set<Uri>>` / `List<Set<Uint8List>>` /
`List<Set<Child>>` / `Map<String, Set<…>>` matrix row (plus a `Box.setLists:
List<Set<T>>` generic row) and asserts pure-JSON wire output and a full
encode→decode round trip through real emitted boundary code.

**RED evidence** — commands run, output excerpted:

- `dart test -j 2 test/release/wire_capability_matrix_test.dart --plain-name "boundary codec honors the matrix"` on the unfixed lib →
  `00:02 +0 -1: Some tests failed.` The generated boundary program exits 255
  with an unhandled exception: the nested-set encode falls through to
  `_ => null` and emits raw objects, which the JSON encoder rejects
  (`JsonUnsupportedObjectError`), so the program never completes a round trip.

```
$ dart test -j 2 test/release/wire_capability_matrix_test.dart --plain-name "boundary codec honors the matrix"
  Unhandled exception:
00:02 +0 -1: Some tests failed.
```

→ +0 -1: the round trip does not complete — the generated boundary program exits 255 with an unhandled exception (the nested-set encode emits raw objects the JSON encoder rejects) on the unfixed lib.

## Cycle 2 — GREEN: every nested-set shape round-trips through the boundary codec

`encode.dart` threads `known`/`wireTypes`/`typeParams` through `_wireExpression`
→ `_encodeElement` → `_encodeListMapElement` and the `towire_body.dart` call
sites; the nested-set `_shapeOfType` now receives them, and the conversion
switch handles `duration` / `uint8List` / `uri` / `node` / `patch` /
`typeParam` (with nullable guards) before the `_ => null` fallback. On the
decode side, `decode_collections.dart` threads the same classification into
`_nestedSetDecode` (via new `known`/`wireTypes` params on `_elementDecode` and
the three `_decodeList`/`_decodeMap`/`_decodeSet` call sites in `decode.dart`)
and its element switch runs the node/patch/typeParam folds, so a nested
`Set<Child>` decodes through `Child.fromWire` instead of a reified cast.

- `dart test -j 2 test/release/wire_capability_matrix_test.dart --plain-name "boundary codec honors the matrix"` →
  `00:12 +1: All tests passed!`
- Full matrix file: `00:38 +14: All tests passed!`
- Blast radius (the four pair tests for the changed sources + the mirror):
  `01:24 +34: All tests passed!`
- `dart analyze --fatal-warnings` on the four lib files → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on the touched files →
  clean.