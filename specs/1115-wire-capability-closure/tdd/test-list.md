---
feature: 1115-wire-capability-closure
branch: feat/issue-1115
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
planned_at: 40b39c37
updated_at: 40b39c37
suite_baseline: green
---
# Test List — 1115: wire-capability closure (Duration, Uint8List, Uri, num, non-String Map)

Backfilled from `tdd/cycle-log.md` (issue #392, scope B). The criterion-3 rows
are the regression that #1139 restored: a generic intent's `toWire` must carry
`encode<T>`, and the earlier surface dropped it.

## Acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `Duration` encodes to a JSON-safe wire value and decodes back to an equal `Duration` | criterion 1 | example | DONE | `test/emission/generic_boundary_codec_test.dart` |
| A2 | `Uint8List` encodes to a JSON-safe wire value and round-trips byte-identical | criterion 1 | property | DONE | `test/emission/generic_boundary_codec_test.dart` |
| A3 | `Uri` encodes to its string form and decodes back to an equal `Uri` | criterion 1 | example | DONE | `test/emission/generic_boundary_codec_test.dart` |
| A4 | `num` keeps its runtime kind across the wire rather than collapsing to `int` or `double` | criterion 1 | example | DONE | `test/emission/boundary_codec_emitter_test.dart` |
| A5 | A non-`String`-keyed `Map` encodes its keys through the key codec instead of stringifying them | criterion 1 | example | DONE | `test/emission/boundary_codec_emitter_test.dart` |
| A6 | A generic intent's `toWire` declares the parameterized encoders its payload names | criterion 2 | example | DONE | `test/emission/intent_emitter/payload_helpers_test.dart` |
| A7 | A generic intent's `toWire` carries `encode<T>` for its type parameters — the criterion-3 regression | criterion 3 | example | DONE | `test/emission/boundary_codec_emitter/encode_typeparams_test.dart` |
| A8 | An inherited encoder keeps its declared name instead of being re-derived per subclass | review #1139 | example | DONE | `test/emission/boundary_codec_emitter/encode_typeparams_test.dart` |
| A9 | A collection deeper than the supported depth is refused rather than silently truncated | review #1139 | example | DONE | `test/emission/boundary_codec_emitter_test.dart` |
| A10 | The intent digest is computed over the wire-capable payload and is stable across hosts | review #1139 | property | DONE | `test/emission/intent_emitter/class_members_test.dart` |

## Notes

- `test/emission/issue_1018_default_constructors_test.dart` covers the default
  constructor the codec path relies on for a field with no example; it is a
  supporting characterization, not one of the four criteria.
