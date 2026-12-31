# TDD Cycle Log — 1561: reject out-of-range integer elements in PatchWire._asUint8List

Scope: `zorphy_annotation/lib/src/patch_wire/wire_value.dart` (`_asUint8List`,
the `List<int>` branch) and its paired test
`zorphy_annotation/test/patch_wire/wire_value_test.dart`.

`_asUint8List` built a `Uint8List` from any `List<int>` via
`Uint8List.fromList`, which masks every element with `& 0xFF` — `[-1, 300]`
decoded as `[255, 44]` with zero `FieldViolation`s. The fix validates
`0 <= b && b <= 255` per element, appends one `FieldViolation` and returns
`null` on the first out-of-range byte; the `Uint8List` fast-path (line 120) is
untouched, so valid `Uint8List` inputs still return the same instance with no
per-element validation.

## Cycle 1 — RED: an out-of-range int element is silently masked

The paired test gains a `rejects out-of-range int elements with a FieldViolation`
case (over `[-1]`, `[256]`, `[-1, 300]`, `[1, -1, 2]`, `[0, 256, 2]`) plus
byte-boundary (`[0, 127, 255]`) and empty-list negative controls. On the
unfixed tree the regression case fails for the issue's exact reason:

**RED evidence (commands run, output excerpted):**

- `dart test -j 2 test/patch_wire/wire_value_test.dart` (run in `zorphy_annotation/`) → `00:00 +13 -1: Some tests failed.`

```
$ dart test -j 2 test/patch_wire/wire_value_test.dart
00:00 +13 -1: ZorphyPatchWire.asUint8List rejects out-of-range int elements with a FieldViolation [E]
  Expected: null
    Actual: [255]
  [-1] must not be silently masked

00:00 +13 -1: Some tests failed.
```

The byte-boundary and empty-list controls pass on the unfixed tree, so they are
negative controls, not masks. The failure is the issue's exact defect:
`[-1]` silently wrapping to `[255]` instead of rejecting.

## Cycle 2 — GREEN: out-of-range elements reject with one FieldViolation

`_asUint8List`'s `List<int>` branch now scans for `byte < 0 || byte > 255`,
appends `FieldViolation(path, 'Uint8List (List<int> bytes 0-255)', _describe(value))`
and returns `null`; the `Uint8List` fast-path is unchanged.

- `dart test -j 2 test/patch_wire/wire_value_test.dart` (run in `zorphy_annotation/`) → `00:00 +29: All tests passed!`
- `dart analyze --fatal-warnings` (run in `zorphy_annotation/`) → `No issues found!`
- `dart test -j 2 test/release/wire_capability_matrix_test.dart` (run in `zorphy/`) → `00:39 +14: All tests passed!` (cross-package patch-envelope consumer; the matrix's `Uint8List` rows still pass and now reject out-of-range element lists through the same shared reader)

Touched-slice sweep green: paired file (29/29), wire capability matrix (14/14),
`dart analyze --fatal-warnings` clean, `dart format` clean on the touched paths.
Full suite deferred to the merge gate (forklift#1184).
