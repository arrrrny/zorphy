# TDD Cycle Log — 1565: align List<num>/Map<K,num> encode widening with decode

Scope: `zorphy/lib/src/emission/boundary_codec_emitter/encode.dart`
(`_encodeElement`: the `_Shape.number` arm returned `null`, so list/map/set num
elements were emitted raw while `_elementDecode` widens via `_boundaryDouble`),
and `zorphy/test/release/wire_capability_matrix_test.dart` (round-trip
regression + negative controls).

The bug: scalar `num` widens via `.toDouble()` (encode.dart:128) and nested
`Set<num>` elements widen (:207), but a `List<num>`/`Map<K,num>` element fell
into the grouped `_Shape.number`/`_Shape.scalar` case and returned `null`
(identity), so encode emitted a raw `int` while decode widened it to `double`.

## Cycle 1 — RED: list/map num elements are not widened on encode

The regression test drives the real emitted codec through a subprocess
(`_buildNumCollectionsProgram` → `_runProgram`): a `NumCollections` value class
with `List<num>`, `Map<String,num>`, `List<int>`, `Map<String,int>`,
`List<double>` fields; it asserts the num elements are `double` on encode and
after a JSON transport hop, with int/double collections as negative controls.

**RED evidence (command run, output excerpted):**

Run against the unfixed `encode.dart`:

- `dart test -j 2 test/release/wire_capability_matrix_test.dart --name "num collection widening"` → `00:02 +0 -1: num collection widening (#1565) List<num>/Map<String,num> widen to double on encode and round-trip [E]` — `Bad state: FAIL: List<num> elements widen to double on encode` (`Expected: <0> Actual: <255>`)

```
Unhandled exception:
Bad state: FAIL: List<num> elements widen to double on encode
```

Fails for the exact target defect: the emitted `List<num>` element is the raw
`int`, not `e.toDouble()`. (The int/double negative controls pass before and
after — they are not the discriminating assertions.)

## Cycle 2 — GREEN: num elements widen on encode, int/double controls unchanged

After the one-function fix in `_encodeElement` (`case _Shape.number:` returns
`'e.toDouble()'` when `widenNumbers && _stripNullable(inner) == 'num'`, else
`null`), re-running the same test and the full matrix contract:

- `dart test -j 2 test/release/wire_capability_matrix_test.dart --name "num collection widening"` → `+1: All tests passed!`
- `dart test -j 2 test/release/wire_capability_matrix_test.dart` → `+15: All tests passed!` (drift gate, boundary contract, #1018 defaults, patch envelope, mock seeder all green — no regression)
- `dart test -j 2 test/emission/boundary_codec_emitter_test.dart` → `+9: All tests passed!` (mirror of the changed emitter)
- `dart format` clean on both touched files; `dart analyze` on the two changed files: 0 issues.

Mutation note (encode.dart is listed in `mutation-scope.xml`): every changed
branch is asserted — the widening check kills a "don't widen num" mutant, and
the int/double negative controls kill a "widen double/int" mutant. The only
behavior-equivalent survivor would be `double.toDouble()` on an already-double
element (identity, no observable change), which is not a behavior gap; the
brief's branch-verification alternative applies.