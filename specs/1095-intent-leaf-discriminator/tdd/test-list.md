---
feature: 1095-intent-leaf-discriminator
branch: fix/issue-1095
loop: outside-in
spec_criteria: 2
updated_at: a335304c
suite_baseline: red
---
# Test List — an intent validates its own discriminator

Backfilled from this spec's `tdd/cycle-log.md` after the cycle landed. The
defect is a generated-code shape: `_leafFromWireBody` in
`BoundaryCodecEmitter` decoded a hierarchy leaf's payload without checking the
`kind` tag it was handed, so a sibling tagged `inspect_product_intent` decoded
through `DeleteProductIntent.fromWire` and returned `ok` instead of a
`FieldViolation` at `/kind`. Cycle 4 of the log found the same hole on a
standalone intent, because `IntentEmitter.toWire` stamps the discriminator on
every intent, not only a leaf.

Both rows are `DONE` against tests that exist and pass on `a335304c`; each was
observed RED first (cycles 1 and 4).

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| A1 | A hierarchy intent leaf validates its own discriminator: a sibling tag and a missing tag each record a `FieldViolation` at `/kind`, and its own wire still round-trips | DONE | `test/emission/boundary_codec_emitter_test.dart` |
| A2 | A standalone intent validates its own discriminator for the same two cases — the stamp and the comparison read one `discriminatorValue` | DONE | `test/emission/boundary_codec_emitter_test.dart` |

## RED evidence

- `dart test -j 2 test/emission/boundary_codec_emitter_test.dart -n '#1095'`
  → `Expected: '/kind'` / `Actual: 'ok'` — first for the leaf (cycle 1), then
  again for the standalone intent once the guard was tightened to
  `superTypes.isNotEmpty` (cycle 4).

## GREEN evidence

- `dart test test/emission/boundary_codec_emitter_test.dart -n '#1095'`
  → `00:16 +2: All tests passed!`
- `dart test test/emission/boundary_codec_emitter_test.dart`
  → all tests passed
- `dart analyze --fatal-infos` on the touched slice → `No issues found!`
