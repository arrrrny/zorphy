---
title: Comprehensive Example
---

This page is a single, comprehensive example demonstrating all major features
of Zorphy.

## Basic Definition & Patching

```dart
@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
  String get name;
  int get age;
  String? get email;
}

// Usage
final user = User(id: 'u1', name: 'Alice', age: 30);
final patched = UserPatch.diff(
  user,
  User(id: 'u1', name: 'Bob', age: 30),
).apply(user);
```

## Wire Serialization

```dart
@ZorphyEntity(principalKey: #id)
abstract class $Product {
  String get id;
  String get name;
  double get price;
  bool get inStock;
}

// Serialization
final wire = product.toWire();
final product2 = Product.fromWire(wire); // ZorphyBoundaryResult<Product>
```

## Sealed Classes & Polymorphism

```dart
@ZorphyUnion()
abstract class $PaymentMethod {
  String get displayName;
}

@ZorphyEntity(principalKey: #cardNumber)
abstract class $CreditCard implements $PaymentMethod {
  String get cardNumber;
  String get expiryDate;
  @override String get displayName => 'Credit Card';
}
```

## Enum Support

```dart
enum UserStatus { active, inactive, suspended, pending }

@ZorphyEntity(principalKey: #id)
abstract class $Account {
  String get id;
  String get username;
  UserStatus get status;
  DateTime get createdAt;
}
```

## Computed Updates with the Patch Algebra

```dart
@ZorphyEntity(principalKey: #id)
abstract class $Counter {
  String get id;
  int get value;
  String get label;
}

// Increment by diffing against the next value, then applying the patch.
final next = CounterPatch.diff(
  counter,
  Counter(id: counter.id, value: counter.value + 1, label: counter.label),
).apply(counter);
```

## Nested Objects & Patching

```dart
@ZorphyValue()
abstract class $Address {
  String get street;
  String get city;
}

@ZorphyEntity(principalKey: #id)
abstract class $PersonWithAddress {
  String get id;
  String get name;
  $Address get address;
}

// Nested patching — the patch carries a nested AddressPatch
final patched = PersonWithAddressPatch.diff(before, after).apply(person);
```

## Self-Referencing Trees

```dart
@ZorphyEntity(principalKey: #id)
abstract class $CategoryNode {
  String get id;
  String get name;
  List<$CategoryNode>? get children;
  $CategoryNode? get parent;
}
```

## Multiple Inheritance

A subtype shares its archetype with its supertype. A `@ZorphyValue` cannot
implement another `@ZorphyValue` as a mixin and stay a value — an entity that
implements a value archetype raises `ZORPHY_E002`. Share fields by declaring a
common `@ZorphyValue` base and an `@ZorphyEntity` that composes it, or model
the shared shape as a `@ZorphyUnion` with value variants:

```dart
@ZorphyValue()
abstract class $Timestamped {
  DateTime get createdAt;
  DateTime? get updatedAt;
}

@ZorphyValue()
abstract class $Identified {
  String get id;
}

// Compose the shared value objects into an entity instead of implementing them.
@ZorphyEntity(principalKey: #id)
abstract class $Post {
  String get id;
  String get title;
  String get content;
  $Timestamped get timestamps;
}
```

## Diffs with the Patch Algebra

```dart
@ZorphyEntity(principalKey: #id)
abstract class $Document {
  String get id;
  String get title;
  int get version;
}

// The patch records the changed fields; changedPaths names their pointers.
final patch = DocumentPatch.diff(doc1, doc2);
// patch.changedPaths → {'/version'}
```

## Generic Classes

```dart
@ZorphyValue()
abstract class $Result<T> {
  bool get success;
  T? get data;
  String? get errorMessage;
}
```

## Explicit Subtypes & `changeTo`

Two concrete subtypes of one root are siblings, and the generator emits a
`changeTo<Sibling>` morph between them (shared fields are copied by reference;
only target-owned fields are asked for):

```dart
@ZorphyValue()
abstract class $Shape {
  String get color;
}

@ZorphyValue()
abstract class $Circle implements $Shape {
  double get radius;
}

@ZorphyValue()
abstract class $Rectangle implements $Shape {
  double get width;
  double get height;
}

// Circle and Rectangle are concrete siblings under $Shape.
final circle = Circle.fromTrusted(color: 'red', radius: 1.0);
final rect = circle.changeToRectangle(width: 10.0, height: 15.0);
```

## Constants & Defaults

```dart
@ZorphyValue()
abstract class $Color {
  int get red;
  int get green;
  int get blue;
  const $Color();
}

@ZorphyValue()
abstract class $StartupOptions {
  const $StartupOptions({this.timeout = const Duration(seconds: 5)});
  Duration get timeout;
}
```

A constructor parameter default (`this.timeout = …`) supplies the generated
constructor's default; a getter initializer does not.
