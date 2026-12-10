# 846 — Patch `isEmpty`/`changedPaths`/`applyIfPresent` + element-level collection deltas (ZRP-W4)

Tracking issue: [arrrrny/zorphy#846](https://github.com/arrrrny/zorphy/issues/846)
(`spec`, `epic`, `v3.0.0`, `breaking-change`, `patch`, `intent`, `wire-protocol`,
`fields`, `descriptor`, `zfastore`, `layer-0`).

## Problem (from the issue)

A listing refresh is, mechanically: `next = parse(…)`,
`patch = ListingPatch.diff(prev, next)`, `store.patch(key, patch)`,
`outbox.enqueue(key, patch)`. Three ergonomics gaps make every consumer write
the same boilerplate and one of them is a correctness problem:

1. **Empty patches bump revisions.** `ZorphyPatch` has `apply`/`compose`/
   `conflictingPaths`, but no public `isEmpty`/`changedPaths`/`applyIfPresent`
   trio to gate a no-change refresh.
2. **Collection fields replace wholesale.** A diff on `List<Offer>` encodes the
   whole list, so an outbox entry / link frame for "one offer's price changed"
   carries every offer — a 200× larger payload than necessary, and a three-way
   merge conflict magnet.
3. **Apply ergonomics** — every consumer writes
   `if (patch.isEmpty) return prev; return patch.apply(prev);`.

## What this branch lands (part 1 of #846)

- `ZorphyPatchAlgebra.applyIfPresent(T current)` — public, documented, on
  `ZorphyPatch<T>`: returns the target itself when the patch is empty.
- `ListPatchDelta.changedPaths` / `MapPatchDelta.changedPaths` — the
  ELEMENT-level pointers a delta touches (`/offer-10`, `/scores/a`, or the
  empty pointer for a whole-value op).
- `PatchBase.changedPaths` folds those under the field, so a patch carrying a
  delta reports `/offers/offer-10`; two deltas that touch different elements are
  disjoint and compose with no conflict, while a whole-list replacement reports
  `/offers` and conflicts with any element edit beneath it.
- `ListPatchOp.upsert` / `ListPatchOp.remove` (`ListUpsert`, `ListRemove`) —
  keyed element operations carrying the element's principal key, with the wire
  form `{op: upsert, index, key, value}` / `{op: remove, index, key}`.
- `ListPatchDelta.diffKeyed(previous, next, keyOf:)` — the minimal element
  diff: one changed element of 200 is one op, and a removal in the middle is one
  op instead of the positional `diff`'s whole-list replacement fallback.
- `ZorphyPatchWire.listDelta` decodes both new ops, all-or-nothing like every
  other step; an `upsert` clears the tracked length (it can append), and a
  `remove` shrinks it.

## What remains (part 2 — not in this PR)

The typed polymorphic patch (`PatchValue`-per-field, emitted by
`PolymorphicPatchEmitter`) still carries a collection field as a whole-value
`PatchValue.set`. Routing an element delta through it is a v3 WIRE-PROTOCOL
change and is NOT in this PR:

- a delta arm on the sealed `PatchValue`, folded by the emitted
  `apply`/`compose`/`invert`/`toWire`/`fromWire`;
- plumbing each element entity's `principalKey` into `PolymorphicPatchEmitter`
  (it currently receives `NameTypeClassComment` name/type text only, so it
  cannot emit `keyOf: (e) => e.id`);
- the patch wire-version bump and the `zorphy_migrator` upcaster the issue
  names;
- the `wire_capability_matrix_test.dart` "collection delta" rows for the
  codec/patch/mock paths, which the matrix's own contract forbids adding before
  the emitter produces the behavior;
- the `zfaStore`/`ZfaSyncOutbox` kernel consumer (`zuraffa_core`, a different
  repository: `ZfaStore.patch` skipping the revision bump on an empty patch and
  `ZfaSyncOutbox.enqueue` dropping empty patches).

Each of those is additive to today's behavior only once the whole chain lands
together, which is why they are one unit in part 2 rather than half of it here.

## Acceptance (issue) vs state on this branch

| Criterion | State |
|---|---|
| `isEmpty`/`changedPaths`/`applyIfPresent` public on `ZorphyPatch<T>`; `diff(a, a).isEmpty == true`; `changedPaths` lists exactly the differing pointers | MET (`applyIfPresent` on the algebra extension beside `changedPaths`; `isEmpty` was already on the interface) |
| A diff on a keyed list of 200 offers where one price changed encodes exactly one element operation; `apply` reproduces `next`; round-trip through the wire codec | MET at the delta + `ZorphyPatchWire.listDelta` level; the emitted typed patch still sets the whole list (part 2) |
| Three-way merge of two element-level deltas touching different elements composes (no conflict) | MET |
| Wire matrix rows (collection delta × codec/patch/mock); api_summary golden; mutation gate 100% on the emitter diff; skill documents the rule | PARTIAL — the delta rule is documented in the guides; the matrix rows and the emitter mutation rows belong to part 2 |
