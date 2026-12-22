# Spec — 1274: reflection-free patchFromWire and keyDigestFromKey on the descriptor

Issue: arrrrny/zorphy#1274 (P1 — unblocks generic `HydrationFacet` isolate
streaming in arrrrny/dart_web_scraper#629). This file records the assessment;
the issue body is the authoritative contract.

## Problem

1. `ZorphyEntityDescriptor<T>` exposes `diff`, `applyPatch`, `conflictingPaths`,
   `composePatches`, `toWire` and `fromWire`, but no `patchFromWire`. A generic
   runtime (`IsolateZfaLink<T>`, `HydrateBatch` worker isolate, `ZfaSyncOutbox`)
   holding only the descriptor cannot decode a `ZorphyPatch<T>` without
   hardcoding `<ConcreteEntity>Patch.fromWire`.
2. The descriptor exposes `keyDigest(T entity)` only. A caller with a composite
   key `(channelId, sellerId, sourceListingId)` must allocate a dummy entity
   just to compute a row's key digest.

## Remediation (as implemented)

Opt-in capability interfaces (the `ZorphyBoundedWireEncodable` shape from
issue #1041) + base-typed extension dispatch, emitted by
`EntityDescriptorGenerator`:

- `ZorphyPatchWireDecodable<T>.patchFromWire(raw)` — delegates to the
  generated `<Name>Patch.fromWire` static and folds the result into
  `ZorphyBoundaryResult<ZorphyPatch<T>>`; the concrete decoder owns the
  envelope's unknown-key policy, so no wire mode is advertised at this seam.
- `ZorphyKeyMapDigestible<T>.keyDigestFromMap(key)` — validates through
  `decodeKey`, formats with the same `_keySegment` chain `keyDigest` builds.
- `ZorphySingleKeyDigestible<T>.keyDigestOf(Object key)` /
  `ZorphyCompositeKeyDigestible<T, K>.keyDigestOf(K key)` — the same encoding
  over a typed key, no entity required.

Nothing new is required on the family interfaces, so a part generated before
this change still compiles; the base-typed seam throws a named
`UnsupportedError` on such a part (issue #1041's pattern).

## Acceptance criteria (1:1 with the issue checklist)

- [ ] Generic code holding only `ZorphyEntityDescriptor<T>` round-trips
      `patch.toWire()` → `descriptor.patchFromWire(wire)` identically to
      `<Entity>Patch.fromWire(wire)`.
- [ ] `descriptor.keyDigestFromMap(descriptor.encodeKey(entity))` equals
      `descriptor.keyDigest(entity)` byte-for-byte for both single and
      composite keys (including nullable components).
- [ ] Pre-existing generated `.zorphy.dart` parts continue compiling without
      breaking changes.

Evidence per item: `tdd/cycle-log.md` (cycles 1–3) and the PR body.
