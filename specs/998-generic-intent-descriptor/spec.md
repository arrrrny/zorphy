# 998 — a generic `@ZorphyIntent` leaf decodes through its descriptor

Issue: arrrrny/zorphy#998. Part of arrrrny/zorphy#847. Unlocks
arrrrny/zuraffa#2377, arrrrny/zuraffa#2379.

## Problem

`ZorphyIntentDescriptor<I>.fromWire(Map<String, Object?> raw)` takes one
argument, while a generic leaf's generated static takes one decoder per type
parameter (ZRP-009, #272). The descriptor therefore fails closed with an
`UnsupportedError`: the leaf is second-class on every path that decodes through
the descriptor (the WAL's `appendIntent`, a bootstrap, a link frame).

## Contract

1. `ZorphyIntentDescriptor<I>` gains
   `fromWireWith(Map<String, Object?> raw, Map<Type, Object? Function(Object?)> decoders)`;
   `fromWire(raw)` delegates with an empty map. A missing decoder is a
   `BoundaryErr` naming the type parameter, never a throw.
2. A generic leaf generates
   `static ZorphyIntentDescriptor<Load<T>> descriptorFor<T>({required T Function(Object?) decodeT})`
   so a consumer binds the decoders once.
3. The factory is discriminator-aware: a sealed root's `fromWireWith` routes to
   a generic leaf by its wire tag.
4. The fail-closed body is replaced by the delegating one, and the test that
   pinned its message is replaced by a decode test.

## Acceptance

- [ ] A generic intent decodes through `descriptorFor<T>(...)` and round-trips
      `toWire`.
- [ ] A decode with a missing decoder answers `BoundaryErr`, naming the type
      parameter.
- [ ] A generic leaf under a sealed root routes through the root's
      `fromWireWith`.
- [ ] The wire matrix gains a generic-intent row and the contract-test fixture
      gains a generic intent leaf.
- [ ] `api_summary` golden updated; mutation gate 100% on the emitter diff.
