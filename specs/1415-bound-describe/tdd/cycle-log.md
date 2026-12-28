# Cycle Log — 1415: dead `_boundaryDescribe` helper in regenerated leafless parts

Issue: arrrrny/zorphy#1415 (unblocks PR #1391 merge). The analyze gate went red
once PR #1391 removed the `zorphy/example/analysis_options.yaml` `.zorphy.dart`
exclusion: the regenerated example output carried an `unused_element` on a dead
helper. The issue title says `boundT`; the surviving red after the #1397
descriptorFor fix is `_boundaryDescribe`, in the same two files the issue names
(`base_shape.zorphy.dart` / `intermediate.zorphy.dart`).

## Root cause

`BoundaryCodecEmitter.usedHelperSpecs`
(`zorphy/lib/src/emission/boundary_codec_emitter.dart`) selected the
`_boundaryDescribe` helper when `shapes.isNotEmpty || hasDispatch || hasLeaf`.
`hasDispatch` was set for ANY non-concrete-leaf node, so a leafless abstract
root/intermediate part (a cross-library base whose subtypes live in another
library/part) got `_boundaryDescribe` emitted — but that part's `fromWire` just
throws `UnsupportedError` and never references the helper, so the emitted part
carried an `unused_element`.

## **RED evidence** (before the fix)

1. Regression test on the unfixed emitter
   (`dart test test/golden/boundary_codec_golden_test.dart -n "leafless dispatch root"`):
   ```
   00:00 +0 -1: ISSUE-0223 usedHelperSpecs — a leafless dispatch root gets no dead describe helper (#1415) [E]
     Expected: not contains '_boundaryDescribe'
     Actual:   ['_boundaryDescribe']
   → +0 -1: Some tests failed.
   ```

2. End-to-end on the PR #1391 branch with the exclusion removed, example
   regenerated (`cd zorphy/example && dart run build_runner build &&
   dart analyze --fatal-infos`):
   ```
   warning - lib/crosslib/base_shape.zorphy.dart:82:8 - The declaration
       '_boundaryDescribe' isn't referenced. - unused_element
   warning - lib/crosslib/intermediate.zorphy.dart:85:8 - The declaration
       '_boundaryDescribe' isn't referenced. - unused_element
   2 issues found.
   ```

## Fix

Tie `_describeHelper` inclusion to what actually references it — typed field
shapes (`shapes.isNotEmpty`) and a local concrete leaf (`hasLeaf`, the schemaVersion
envelope check, #542) — and drop the coarse `hasDispatch` term. A leafless
abstract root/intermediate throws/forwards and references neither, so it no
longer emits the dead helper; a part with a local leaf still emits it (the
leaf's envelope check uses it).

- `zorphy/lib/src/emission/boundary_codec_emitter.dart` — condition
  `shapes.isNotEmpty || hasLeaf`; removed the `hasDispatch` term and variable.
- `zorphy/test/golden/boundary_codec_golden_test.dart` — the old assertion that
  a leafless root keeps the helper encoded the bug; replaced with
  "a leafless dispatch root gets no dead describe helper (#1415)" (expects
  exclusion) plus "a root with a local leaf keeps describe" (positive control).

## **GREEN evidence** (after the fix)

1. Regression test: `dart test test/golden/boundary_codec_golden_test.dart` →
   All tests passed (+32), including both new tests.
2. End-to-end on the PR #1391 branch with the exclusion removed, example
   regenerated (`dart run build_runner build && dart analyze --fatal-infos`):
   `No issues found!`
3. `dart analyze` / `dart format --set-exit-if-changed` on the changed files →
   clean.
4. Consumers (`generic_boundary_codec_test`, `schema_migration_upcaster_test`,
   `enum_wire_boundary_test`) → All tests passed (+3).
