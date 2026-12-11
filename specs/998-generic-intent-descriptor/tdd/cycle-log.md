# Cycle Log — 998: a generic `@ZorphyIntent` leaf decodes through its descriptor

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-11. Issue: arrrrny/zorphy#998.

---

## Cycle 1 — the descriptor carries decoders for a generic leaf (U1–U4)

**Test-first step.** Wrote the generic-leaf case into
`zorphy/test/emitters/intent_emitter_test.dart` (a sealed `$ProductIntent`
root and a `$BoxIntent<T>` leaf, executed as a real program) BEFORE fixing the
emitter: bound `descriptorFor<T>(decodeT:)`, decoded the payload, round-tripped
`toWire`, asked for a missing decoder, and routed the same payload through the
root's `fromWireWith`.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart`
  → `00:24 +9 -1: Some tests failed.`
  - `intents.zorphy.dart:387:50: Error: The argument type
    'Object? Function(Object?)' can't be assigned to the parameter type
    'T Function(Object?)'.` at
    `return BoxIntent.descriptorFor<T>(decodeT: decodeT)`.
  - `main.dart:23:46: Error: 'BoundaryErr' isn't a type.` (the probe's first
    draft named the result type without importing the annotation package).

**GREEN step.** Implemented (smallest change set):

- `zorphy_annotation/lib/src/zorphy_intent_descriptor.dart`:
  `fromWireWith(raw, decoders)` on the interface, documented as the generic
  seam `fromWire` delegates to.
- `zorphy/lib/src/emitters/intent_emitter.dart`:
  - `_subtreeTypeParameters` / `_bareTypeName` / `_typeParameterBound` /
    `_registryTypeArguments` — a descriptor is generic over the type parameters
    of its whole subtree, so a root can route a generic leaf.
  - `_descriptorClass` emits `fromWireWith`; a generic leaf checks each
    decoder, answers a named `BoundaryErr` when one is missing, adapts the
    plain `Object? Function(Object?)` to the codec's
    `ZorphyBoundaryResult<T> Function(raw, {mode, depth, maxDepth})`, and calls
    the leaf's static.
  - `_dispatchDecodeBody` routes a generic leaf by discriminator through the
    leaf's `descriptorFor<T>` and re-types the result onto the root.
  - `_descriptorFactory` emits `descriptorFor<T>({required T Function(Object?)
    decodeT})` on every node whose subtree is generic; the registry field
    instantiates the descriptor at each parameter's bound.
  - `_genericFromWireFailure` is deleted.

**GREEN evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart`
  → `00:07 +1: All tests passed!` (the new case)
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart
  test/runtime/intent_emitter_evaluated_test.dart`
  → `00:13 +17: All tests passed!`
- `cd zorphy_annotation && dart test test/zorphy_intent_descriptor_test.dart`
  → `+5: All tests passed!`
