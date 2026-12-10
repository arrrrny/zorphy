---
feature: 956-intent-strict-wire-roundtrip
branch: fix/issue-956
stack: dart
test_command: "cd zorphy && dart test test/emission/boundary_codec_emitter_test.dart"
full_suite_command: "cd zorphy && dart test -j 2"
analyzer_command: "cd zorphy && dart analyze lib/src/emission/boundary_codec_emitter.dart test/emission/boundary_codec_emitter_test.dart"
status: done
---

# Test List — 956: intent strict wire round-trip

Every behavior traced to an acceptance criterion (AC) of
[arrrrny/zorphy#956](https://github.com/arrrrny/zorphy/issues/956). States:
`pending → red → green → refactored`. Evidence per cycle lives in
`tdd/cycle-log.md` (append-only).

## Outer (acceptance) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| A1 | For every generated intent archetype (hierarchy leaf, standalone intent, polymorphic root), `X.fromWire(x.toWire(), mode: ZorphyWireMode.strict)` is `BoundaryOk` | AC-1 | green |
| A2 | A strict decode still rejects a genuinely unknown key (`{'targetId': 't', 'bogus': 1}` reports `/bogus`) — the trust boundary is not weakened | AC-2 | green |
| A3 | A polymorphic root's strict decode still dispatches on the discriminator and returns the leaf | AC-3 | green |
| A4 | The zuraffa durable-use-case path runs end to end against the fixed release (`zfa make usecase` output executes its first phase) | AC-4 | pending — downstream: needs the fixed zorphy release published and a zuraffa checkout; the zorphy contract it consumes is A1 |

## Inner (unit) behaviors

| ID | Behavior | Traces to | State |
|----|----------|-----------|-------|
| U1 | The strict declared-key set of a leaf includes the discriminator exactly when its encode side stamps it: a hierarchy leaf (`superTypes` non-empty) and every intent node | AC-1 | green |
| U2 | A `kind`-bearing payload field keeps its meaning (the resolver refuses a payload field named after the discriminator, so the set entry is unambiguous) | AC-1 | green |
