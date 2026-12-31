---
feature: 1566-nullable-enum-map-key
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1566: reject nullable enum map keys

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | boundary codec emission rejects nullable enum map keys with a clear `StateError` instead of emitting JSON-incompatible key code | #1566 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart` |
| A2 | patch envelope encode/decode arms reject nullable enum map keys, including nested maps | #1566 | unit | DONE | `zorphy/test/emission/polymorphic_patch_emitter/method_helpers_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | non-nullable enum map keys and non-enum map keys retain existing behavior | #1566 | unit | DONE | `zorphy/test/emission/boundary_codec_emitter/encode_test.dart`, `zorphy/test/emission/polymorphic_patch_emitter/method_helpers_test.dart` |
| N2 | nested nullable enum map keys are rejected recursively in patch key encode/decode | #1566 | unit | DONE | `zorphy/test/emission/polymorphic_patch_emitter/method_helpers_test.dart` |

## Out of scope

- A repository-wide codec redesign; only nullable enum map-key classification and patch key arms change.
- The full suite; the merge gate owns it.

## Verification commands

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter/encode_test.dart test/emission/polymorphic_patch_emitter/method_helpers_test.dart`
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart`
