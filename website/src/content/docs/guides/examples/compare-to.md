---
title: Compare Helpers
---

Field-by-field diffing is shown here. In v3 the comparison surface
is the reflection-free descriptor plus the patch algebra: `Entity.descriptor`
exposes `ZorphyField<E, T>` selectors, and `<Entity>Patch.changedPaths` /
`conflictingPaths` report exactly which JSON pointers two instances differ on.

```dart
@ZorphyEntity(principalKey: #id)
abstract class $Person {
  String get id;
  String get name;
  int get age;
}
```

```dart
final a = Person(id: 'p1', name: 'Ada', age: 30);
final b = Person(id: 'p1', name: 'Ada', age: 31);

// The patch carries the changed fields; changedPaths names their pointers.
final patch = PersonPatch.diff(a, b);
print(patch.changedPaths); // {/age}
```
