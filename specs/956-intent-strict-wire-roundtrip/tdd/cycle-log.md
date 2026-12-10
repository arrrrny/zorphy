# TDD Cycle Log — 956: intent strict wire round-trip

Scope: the boundary codec's strict-mode declared-key set for `@ZorphyIntent`
nodes. `IntentEmitter.toWire` stamps the discriminator unconditionally, but
`BoundaryCodecEmitter._leafFromWireBody` admitted it only for a node with
`superTypes` — so a standalone intent refused its own wire, and the strict
trust boundary rejected a key the encoder itself had written.

Files: `zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/test/emission/boundary_codec_emitter_test.dart` (new).

## Cycle 1 — RED: a standalone intent refuses its own discriminator

```bash
cd zorphy
dart test -j 2 test/emission/boundary_codec_emitter_test.dart
```

**RED evidence:**

  → `00:09 +1 -2: Some tests failed.`

```text
00:06 +0 -1: #956 — strict mode accepts the archetype's own discriminator every intent archetype round-trips in strict mode [E]
  Expected: 'ok'
    Actual: 'err:/kind'
00:07 +0 -2: #956 — strict mode accepts the archetype's own discriminator strict mode still rejects a genuinely unknown key [E]
00:09 +1 -2: Some tests failed.

Failing tests:
  test/emission/boundary_codec_emitter_test.dart: #956 ... every intent archetype round-trips in strict mode
  test/emission/boundary_codec_emitter_test.dart: #956 ... strict mode still rejects a genuinely unknown key
```

The hierarchy leaf and the polymorphic root already passed; only the
standalone intent (`PingIntent`, no `superTypes`) reported `/kind` as an
unknown key.

## Cycle 2 — GREEN: admit the discriminator whenever the encode side stamps it

Fix: `_leafFromWireBody` includes `node.discriminatorKey` in its declared set
when `node.superTypes.isNotEmpty` **or** `node.archetype == ArchetypeKind.intent`.

```bash
cd zorphy
dart test -j 2 test/emission/boundary_codec_emitter_test.dart
```

  → `00:07 +3: All tests passed!`

## No-regression slice

```bash
cd zorphy
dart test -j 2 test/generation/intent_wire_boundary_test.dart \
  test/enterprise/wire_mode_and_max_depth_test.dart \
  test/emission/intent_descriptor_test.dart \
  test/generation/polymorphic_intent_digest_test.dart
dart test -j 2 test/release/wire_capability_matrix_test.dart \
  test/runtime/wire_mode_evaluated_test.dart \
  test/emission/sealed_union_root_to_wire_test.dart \
  test/generation/wire_fixtures_fuzz_test.dart
dart analyze lib/src/emission/boundary_codec_emitter.dart \
  test/emission/boundary_codec_emitter_test.dart
```

  → `01:00 +39: All tests passed!`
  → `00:12 +14: All tests passed!`
  → `No issues found!`

## Downstream criterion

The zuraffa durable-use-case criterion (AC-4) needs the fixed zorphy release
published and a zuraffa checkout; it cannot run in this repo. The zorphy-side
contract it consumes is covered by the strict round-trip above.
