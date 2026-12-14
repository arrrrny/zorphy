# TDD Cycle Log — Issue #1095

Append-only evidence for the hierarchy intent leaf's `fromWire` ignoring its
own discriminator tag (`zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`_leafFromWireBody`).

## Cycle 1 — RED: a leaf decoded a sibling-tagged payload

**Test-first step.** `zorphy/test/emission/boundary_codec_emitter_test.dart`
gains `#1095 — a leaf validates its own discriminator`: the composed intent
fragment is compiled and executed, and `DeleteProductIntent.fromWire` is handed
its own wire, the same wire relabelled `kind: inspect_product_intent`, and the
same wire with `kind` removed.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart -n '#1095'`
  → `00:06 +0 -1: #1095 — a leaf validates its own discriminator a leaf rejects a sibling tag and a missing tag [E]`
  → `Expected: '/kind'`
  → `  Actual: 'ok'`
  → `00:06 +0 -1: Some tests failed.`

## Cycle 2 — GREEN

`_leafFromWireBody` now validates `rawMap[discriminatorKey]` against the
node's own `discriminatorValue` for a hierarchy intent leaf, recording a
`FieldViolation` at `/<key>` for a sibling tag or a missing tag. `toWire`
always stamps the tag, so the leaf's own wire still round-trips.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart -n '#1095'`
  → `00:07 +1: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart`
  → `00:25 +8: All tests passed!`

## Cycle 3 — the touched slice

- `cd zorphy && dart test -j 2 test/generation/intent_wire_boundary_test.dart test/emission/intent_emitter_test.dart test/emission/intent_descriptor_test.dart test/golden/boundary_codec_golden_test.dart test/runtime/intent_descriptor_generic_test.dart`
  → `01:45 +63: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/dollar_field_name_escape_test.dart test/generation/polymorphic_intent_digest_test.dart test/generation/wire_fixtures_fuzz_test.dart test/golden/entity_and_value_golden_test.dart test/golden/mock_data_golden_test.dart test/runtime/intent_emitter_evaluated_test.dart test/runtime/issue_1025_field_wire_metadata_runtime_test.dart`
  → `00:39 +76: All tests passed!`
- `cd zorphy && dart format lib/src/emission/boundary_codec_emitter.dart lib/src/emission/mock_fixture_emitter.dart test/emission/boundary_codec_emitter_test.dart`
  → `Formatted 3 files (2 changed) in 0.09 seconds.`
- `cd zorphy && dart analyze --fatal-infos lib/src/emission/boundary_codec_emitter.dart lib/src/emission/mock_fixture_emitter.dart test/emission/boundary_codec_emitter_test.dart`
  → `No issues found!`

The full suite is deferred to the merge gate (brief §5).

## Cycle 4 — RED: a standalone intent ignored its own tag

**Review follow-up (PR #1096).** The guard added in cycle 2 required
`superTypes.isNotEmpty`, but `IntentEmitter.toWire` stamps the discriminator on
EVERY intent, standalone included. `#1095` gains a second test: the standalone
`PingIntent` is handed its own wire, the wire relabelled
`kind: inspect_product_intent`, and the wire with `kind` removed.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart -n '#1095'`
  → `00:06 +1 -1: #1095 ... a standalone intent rejects a foreign tag and a missing tag [E]`
  → `Expected: '/kind'`
  → `  Actual: 'ok'`

## Cycle 5 — GREEN

The guard is now `node.archetype == ArchetypeKind.intent` alone: the stamp and
the comparison read the same `discriminatorValue`, so a leaf's own wire still
round-trips.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart -n '#1095'`
  → `00:07 +2: All tests passed!`
