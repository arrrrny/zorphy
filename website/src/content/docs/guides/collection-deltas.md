---
title: Collection Deltas
---

A whole-list replacement is the fallback, not the rule. `ListPatchDelta` and
its map counterpart `MapPatchDelta` address collection elements individually,
so one changed element is one operation instead of re-sending the whole
collection.

## List delta

```dart
final delta = ListPatchDelta.diffKeyed(
  previous,
  next,
  keyOf: (offer) => offer.id,
);

delta.ops;          // [ListPatchOp<Offer>.upsert(10, Offer('offer-10', 999), key: 'offer-10')]
delta.changedPaths; // {'/offer-10'}
delta.apply(previous); // == next
```

Wire form — `upsert` carries the value, `remove` carries the key:

```json
{"ops": [
  {"op": "upsert", "index": 10, "key": "offer-10", "value": {"id": "offer-10", "price": 999}},
  {"op": "remove", "index": 7, "key": "offer-7"}
]}
```

`ZorphyPatchWire.listDelta` decodes both, all-or-nothing: one bad step fails the
whole field rather than silently dropping an operation.

## Map delta

`MapPatchDelta` follows the same rule with the entry key as the JSON-pointer
token (`/scores/a` for the key `a`):

```dart
final delta = MapPatchDelta.diffKeyed(previousScores, nextScores);
// a changed entry reports '/scores/a', a whole-map replacement reports '/scores'
```

A field's `changedPaths` names the element a delta touched — `/offers/offer-10`
for a list, `/scores/a` for a map entry — and a whole-value operation reports
the field itself (`/offers`, `/scores`). That is what makes three-way merge
useful on collections: two deltas that touch different elements are disjoint and
compose with no conflict, while a whole-collection replacement conflicts with
any element edit beneath it. A removal also reports the field itself: it shifts
every later position, so no edit stacked on top of it can be trusted.

Keys are escaped as one RFC 6901 token (`/scores/a~1b` for the key `a/b`), so a
key containing `/` or `~` never reads as a nested pointer.

## Limits

- a reordering costs one `upsert` per moved element — the op vocabulary has no
  `move` step;
- element deltas are positional on the wire, so two deltas derived from the same
  base merge only while neither changes the collection length. `compose`
  concatenates the steps; a removal reports the field and conflicts, and an
  appending `upsert` is positional at the tail;
- `ListPatchDelta.diffKeyed` needs `keyOf`.

## The generated typed patch is whole-value

The generated typed patch (`PatchValue`-per-field) still carries a collection as
a whole value. Routing element deltas through the emitted patch surface is the
wire-protocol half of [#846](https://github.com/arrrrny/zorphy/issues/846) — the
delta types above are the wire-protocol half that exists today.