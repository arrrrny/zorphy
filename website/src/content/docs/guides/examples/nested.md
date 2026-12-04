---
title: Nested Objects
---

Zorphy handles nested entities, self-references, and nested patching. See
`zorphy/example/lib/v3_archetypes/v3_archetypes.dart` for runnable archetypes.

```dart
@ZorphyValue()
abstract class $Address {
  String get street;
  String get city;
}

@ZorphyEntity(principalKey: #id)
abstract class $Person {
  String get id;
  String get name;
  int get age;
  $Address get address;
}
```

## Nested patching

A patch diff carries a nested sub-patch for a nested `@ZorphyValue` /
`@ZorphyEntity` field, so applying it updates only the changed leaf:

```dart
final before = person;
final after = Person(
  id: person.id,
  name: person.name,
  age: person.age,
  address: Address(street: person.address.street, city: 'Los Angeles'),
);
final personPatch = PersonPatch.diff(before, after);
final updated = personPatch.apply(person);
```

## Self-referencing trees

```dart
@ZorphyEntity(principalKey: #id)
abstract class $CategoryNode {
  String get id;
  String get name;
  List<$CategoryNode>? get children;
  $CategoryNode? get parent;
}
```
