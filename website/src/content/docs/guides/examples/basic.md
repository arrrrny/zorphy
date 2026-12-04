---
title: Basic Entity
---

This page focuses on the essentials: fields, constructors, equality, and
patching. See `zorphy/example/lib/` for runnable archetypes.

```dart
@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
  String get name;
  int get age;
  String? get email;
}
```

## Highlights

- Instantiate the generated `User` with named parameters.
- A `UserPatch` captures a partial update as data — diff two instances, then
  apply the patch to a target.
- Equality is structural, not identity-based.

```dart
final user = User(id: 'u1', name: 'Alice', age: 30);

// A patch is the v3 way to express a partial update: diff two instances,
// then apply the patch to a target.
final patch = UserPatch.diff(user, User(id: 'u1', name: 'Alice', age: 31));
final updated = patch.apply(user);
```
