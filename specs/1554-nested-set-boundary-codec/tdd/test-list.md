---
feature: 1554-nested-set-boundary-codec
branch: fix/issue-1554
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 5
planned_at: b551516c
updated_at: b551516c
suite_baseline: green
---
# Test List — 1554: nested `Set<T>` in the boundary codec

Backfilled from `tdd/cycle-log.md` (issue #1554). Root cause: the boundary
emitter's nested-`Set` element case classified the inner element without the
field's known/wire types, so a `Set<Child>` inner fell to `_ => null` and
emitted raw JSON objects (encoding a `List<Set<Child>>` threw
`JsonUnsupportedObjectError`); the decoder had the mirror gap (a reified cast
that fails on a JSON map). Fix: thread `known`/`wireTypes` through both walks
and run the full element-conversion switch (duration, uint8List, uri, node,
patch, typeParam) for nested-set elements, on encode and decode.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | `List<Set<Duration>>`, `List<Set<Uri>>`, `List<Set<Uint8List>>`, `List<Set<Child>>` and `Map<String, Set<…>>` matrix rows emit pure-JSON wire output and round-trip through real emitted boundary code | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |
| 2 | A generic `Box.setLists: List<Set<T>>` row round-trips | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |
| 3 | The nested-set element conversion switch handles every shape (duration / uint8List / uri / node / patch / typeParam with nullable guards) | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |
| 4 | The decoder's nested-`Set` path decodes through `Child.fromWire` instead of a reified cast | DONE | `zorphy/test/release/wire_capability_matrix_test.dart` |

## Evidence

- `dart test -j 2 test/release/wire_capability_matrix_test.dart --plain-name "boundary codec honors the matrix"` → red on the unfixed lib (generated program exits 255 with `JsonUnsupportedObjectError`), green on the fix; full matrix file `+14: All tests passed!`.
- Blast-radius slice (the four pair tests for the changed sources + the mirror) green; the four sources are registered in `mutation-scope.xml`.