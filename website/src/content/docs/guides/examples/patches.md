---
title: Patch Updates
---

Patch helpers generate small, composable updates. This references `basic_example.dart`, `nested_example.dart`, and `no_patch_example.dart`.

In v3 every entity/value archetype gets a `<Name>Patch` — there is no toggle to
turn it off. A patch is produced by `diff` and applied with `apply`.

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
final personPatch = PersonPatch.diff(before, after); // carries a nested AddressPatch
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
  `{'/price', '/address/city'}`. Nested patches expand to their leaf paths, so
  two edits under one object conflict only on the leaf they share.
- `conflictingPaths(other)` — the exact set of paths BOTH patches change — the
  conflict set a three-way sync surfaces. Disjoint edits return an empty set.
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
