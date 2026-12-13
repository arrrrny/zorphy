# 1060 — generic codecs across archetypes, descriptor stays entity-only

Issue: arrrrny/zorphy#1060 (ZRP-38-01b). Split out of arrrrny/zorphy#1025 and
scoped by Oracle Ruling 1 (2026-12-13).

## Problem

The ZRP-009 (#272) codec surface is parameterized for generic classes, but a
generic **dispatch** node (a sealed union/entity/state root) was pruned from the
codec walk, so `@ZorphyUnion` roots such as `AsyncSlice<T>` had no
`fromWire<T>` at all. At the same time `@ZorphyEntity` on a generic class
silently produced a half-surface: no `<Entity>Patch<T>`, no `descriptor<T>`,
and no hint that a generic archetype is not a persisted aggregate root.

## Decision A — ZRP-009 is preserved exactly

No signature changes. `fromWire<T>` keeps
`ZorphyBoundaryResult<T> Function(Map<String, Object?> raw, {ZorphyWireMode mode, int depth, int maxDepth}) decodeT`
and its `mode` / `depth` / `maxDepth` defaults; `toWire` keeps its optional
`encodeT` and recursion knobs. Downstream consumers (`zuraffa_core`'s
`AsyncSlice<T>`) already compile against this contract, and the callbacks are
the Trap 22 closures: caller-supplied, `dart:mirrors`-free, AOT-safe.

## Decision B — the descriptor stays entity-only

`ZorphyEntityDescriptor` is not emitted for a generic node, and neither is a
generic `<Entity>Patch<T>`. `ZfaTypeRegistry` keys persisted descriptors by a
closed runtime `Type` and a deterministic wire identity; a generic type is an
open parametric envelope, never a `ZfaStore` aggregate root.
`EntityDescriptorGenerator._emittable` keeps excluding generic nodes.

Instead the mistake is diagnosed: `ProjectValidator` reports
`ZORPHY_W002` (a warning with a fix suggestion) for `@ZorphyEntity` on a class
that declares type parameters, directing the author to `@ZorphyValue<T>` or
`@ZorphyState<T>`.

## Codec generalization (Decision A implemented)

- `BoundaryCodecEmitter.fromWire` / `toWire` treat **every** node with type
  parameters as generic, not just a concrete leaf: the static re-declares the
  type parameters (with bounds) and takes one decoder/encoder per parameter.
- `BoundaryCodecEmitter.leavesOf` no longer prunes a subtree at a generic node,
  so a generic dispatch can enumerate its leaves.
- A generic dispatch forwards its decoders/encoders **positionally** to the
  generic leaf it routes to:
  `Leaf.fromWire<T>(raw, decodeT, mode: mode, depth: depth, maxDepth: maxDepth)`
  and `value.toWire(depth: depth, encodeT: encodeT)`. The leaf instantiates its
  own re-declared parameters with the root's arguments, so the decoder types
  match exactly and no cast is needed.
- A generic leaf is routed from a NON-generic dispatch only when the dispatch
  is generic. A non-generic root's static has no decoders to forward, so its
  behavior is byte-identical to before: the generic leaf stays on the
  descriptor path.
- `ArchetypeComposer._walkCodec` yields generic dispatch nodes, and
  `satisfyPrunedGenerics` never clobbers a codec it already emitted.

## Acceptance

- [x] Generic value/state/union archetypes keep the ZRP-009 signature and
      round-trip `fromWire<T>` / `toWire`.
- [x] `EntityDescriptorGenerator._emittable` still excludes generic nodes.
- [x] `@ZorphyEntity` on a generic class reports `ZORPHY_W002` with the
      `@ZorphyValue<T>` / `@ZorphyState<T>` fix.
- [x] Gates: format, analyze on the touched paths, the touched suites and the
      wire matrix; the full suite is deferred to the merge gate.
