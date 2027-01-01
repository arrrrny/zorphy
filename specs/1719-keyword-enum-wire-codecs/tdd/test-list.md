---
feature: 1719-keyword-enum-wire-codecs
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1719: wire-aware enum boundary codecs

RED/GREEN evidence lives in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | A keyword-escaped enum member with a custom wire value decodes by wire value, not by `Enum.name` | #1719 | unit/integration | DONE | `zorphy/test/generation/keyword_enum_wire_codec_test.dart`, `zorphy/test/release/wire_capability_matrix_test.dart` |
| A2 | Encoding writes the enum's own wire value (`as`) through the boundary codec, including list elements, map values and enum map keys | #1719 | unit/integration | DONE | `zorphy/test/generation/keyword_enum_wire_codec_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | The boundary codec emitter uses the enum's own wire codec (static `fromWire` + instance `toWire`) when the enum declares both, and keeps the name path for plain enums | #1719 | unit | DONE | `zorphy/test/generation/keyword_enum_wire_codec_test.dart` |
| N2 | Unknown wire values on a wire-aware enum are a named violation, not a throw (negative control) | #1719 | unit | DONE | `zorphy/test/generation/keyword_enum_wire_codec_test.dart` |

## Out of scope

- A repository-wide enum emitter rewrite; the fix is confined to wire-aware enum decoding/encoding in the boundary codec emitter and parser.
- Full suite; the merge gate owns the complete run.

## Verification commands

- `cd zorphy && dart test -j 2 test/generation/keyword_enum_wire_codec_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`