---
title: Filters and Queries
---

This combines `query_example.dart`, `filter_non_generic_example.dart`, and
`filter_generic_example.dart`.

`ProductFields` carries a `ZorphyField` per field. Each field builds a
`ZorphyFilter` through its own methods (`equals`, `lessThan`, `contains`, …),
and you combine filters with `ZorphyAnd` / `ZorphyOr` or the chained `and` /
`or` calls — there is no separate `And` constructor on this surface.

## The descriptor and its fields

```dart
@ZorphyEntity(principalKey: #id)
abstract class $Product {
  String get id;
  String get name;
  double get price;
  DateTime get createdAt;
  bool get isAvailable;
}
```

```dart
// Product.descriptor.fields carries a Field<Product, T> per field.
final price = Product.descriptor.fields.firstWhere((f) => f.name == 'price');
```

## Build filters

```dart
final filter = ZorphyAnd<Product>([
  ProductFields.isAvailable.equals(true),
  ProductFields.price.lessThan(1000.0),
  ProductFields.name.contains('Pro'),
]);
// or chain the field methods:
final chained = ProductFields.isAvailable
    .equals(true)
    .and(ProductFields.price.lessThan(1000.0));
```

## Sort helpers

```dart
final sortByPrice = ProductFields.price.desc(); // a ZorphySort<Product>
```

## In-memory evaluation

The generated fields produce `ZorphyFilter` / `ZorphySort` values. The
in-memory query extension on `Iterable` consumes the separate `Filter` / `Sort`
types from `zorphy_annotation/lib/src/query`, so evaluate a generated filter
with `where(filter.matches)` and order with `sortByPrice.sort(...)`:

```dart
final results = sortByPrice.sort(products.where(filter.matches));
```

## Generic filter fields

```dart
@ZorphyValue()
abstract class $CreateParams<T, P> {
  T get data;
  P? get params;
}

final dataField = CreateParams.descriptor.fields.firstWhere((f) => f.name == 'data');
// or the typed selector: CreateParams.descriptor.data
```
