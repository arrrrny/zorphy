---
title: Static Helpers
---

Static helpers you declare on an archetype stay on the declaring `$`-class —
they are **not** copied onto the generated concrete class (Dart does not
inherit static members). Call them on the declaring class:

```dart
@ZorphyEntity(principalKey: #id)
abstract class $Category {
  String get id;
  String get name;
  String? get description;

  static Category undefined() => Category(
    id: 'undefined',
    name: 'undefined',
    description: 'Used for passing barcode etc',
  );

  static Category create({
    required String id,
    required String name,
    String? description,
  }) => Category(id: id, name: name, description: description);
}
```

```dart
// Call the helpers on the declaring $Category class, not on Category:
final blank = $Category.undefined();
final made = $Category.create(id: 'c1', name: 'Books');
```

Static helpers are useful for canned instances, defaults, and convenience APIs.
