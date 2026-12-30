---
title: Patch Updates
---

Patch helpers generate small, composable updates. In v3 every entity and state archetype
gets a `<Name>Patch` (value / union / intent archetypes get no patch) —
there is no toggle to turn it off. A patch is
produced by `diff` and applied with `apply`.

## Patch a single entity

```dart
final patch = UserPatch.diff(
  user,
  User(id: 'u1', name: 'Alice', age: 32, email: 'alice@example.com'),
);
final patched = patch.apply(user);
```

## Nested patching

```dart
final personPatch = PersonPatch.diff(before, after); // carries the nested address as a whole-value PatchValue.set (not a leaf sub-patch)
final updated = personPatch.apply(person);
```

## Compose and invert

```dart
final combined = patchA.compose(patchB); // left-to-right
final undo = patch.invert(before);        // captures prior values
```

## Three-way sync: `changedPaths`, `conflictingPaths`, `composePatches`

A generated `<Name>Patch` carries the three-way-merge surface (dev.3, #248):

- `changedPaths` — the set of JSON pointers this patch touches, e.g.
  `{'/price', '/address'}`. A changed nested object is one whole-value
  `PatchValue.set`, so the pointer names the object, not its leaves — two edits
  under one object share that pointer and conflict on it.
- `conflictingPaths(other)` — the set of paths at which the two patches
  conflict, including **ancestor overlaps**: a whole-value replacement conflicts
  with any other edit beneath it, so replacing `/address` while the other patch
  also touches `/address` (as a whole value, however deep its nested edit)
  reports `/address`. The reported path need not appear in both patches'
  `changedPaths`. Disjoint edits (different objects) return an empty set.
- `composePatches(next)` — the three-way-merge name for `compose`, with
  identical left-to-right semantics.

```dart
final mine = ProfilePatch.diff(base, localEdit);
final theirs = ProfilePatch.diff(base, remoteEdit);

// Which JSON pointers did both sides change?
final conflicts = mine.conflictingPaths(theirs); // e.g. {'/name'}

// Only compose automatically when the edits are disjoint. If conflicts is
// non-empty, left-to-right composition would apply the remote value after the
// local one and silently lose the local edit — route the conflict to
// resolution instead.
final merged = conflicts.isEmpty
    ? mine.composePatches(theirs).apply(base)
    : resolveConflict(base, mine, theirs); // your three-way resolution
```

## Empty patches are free — `applyIfPresent`

`applyIfPresent` is the gate every refresh loop writes by hand:

```dart
next = patch.applyIfPresent(current); // == current (identical) when isEmpty
```

An empty patch returns the target **itself**, so a no-change refresh costs no
allocation, no store write and no subscriber notification:

```dart
final patch = ListingPatch.diff(previous, parsed);
if (patch.isEmpty) return;                 // nothing moved
store.patch(listing.key, patch);           // one write, one notify
current = patch.applyIfPresent(current);   // zero-copy on an empty patch
```

## Collection deltas: element-level, keyed by the element's principal key

A whole-list replacement is the fallback, not the rule. `ListPatchDelta`
addresses list elements individually:

```dart
// One changed price in a 200-offer catalogue is ONE operation, and a removal
// in the middle is ONE operation — the positional diff cannot express the
// second, so it falls back to re-sending all 200.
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

**The rule.** A field's `changedPaths` names the *element* a delta touched —
`/offers/offer-10` — and a whole-value operation reports the field itself
(`/offers`). That is what makes the three-way merge useful on collections: two
deltas that touch different elements are disjoint and compose with no conflict,
while a whole-list replacement conflicts with any element edit beneath it. A
removal also reports the field itself: it shifts every later position, so no
edit stacked on top of it can be trusted.

Keys are escaped as one RFC 6901 token (`/scores/a~1b` for the key `a/b`), so a
key containing `/` or `~` never reads as a nested pointer.

`MapPatchDelta` follows the same rule with the entry key as the token
(`/scores/a`).

Three limits are deliberate:

- a reordering costs one `upsert` per moved element — the op vocabulary has no
  `move` step;
- element deltas are positional on the wire, so two deltas derived from the
  same base merge only while neither changes the list length. `compose`
  concatenates the steps; a removal reports the field and conflicts, and an
  appending `upsert` is positional at the tail;
- `ListPatchDelta.diffKeyed` needs `keyOf`. The generated typed patch
  (`PatchValue`-per-field) still carries a collection as a whole value; routing
  element deltas through the emitted patch surface is the wire-protocol half of
  [#846](https://github.com/arrrrny/zorphy/issues/846).
