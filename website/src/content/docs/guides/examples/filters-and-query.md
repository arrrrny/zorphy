---
title: Filters and Queries
---

This page shows the generated `<Entity>Fields` selectors, the filters and
sorts they build, and how to evaluate them in memory against an `Iterable`.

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
// Product.descriptor.fields carries a ZorphyField<Product, T> per field.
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

## Query fields — the family per scalar kind

Every generated field carries the same filter/sort family, so a kind never
falls back to a hand-written `where((p) => …)` closure. Which operators apply
is decided by the field's **value type**, statically:

| Field value kind | `equals` / `notEquals` | `oneOf` / `isIn` | `lessThan` `lessOrEqual` `greaterThan` `greaterOrEqual` | `inRange(lo, hi)` | `isNull` / `isNotNull` | `asc` / `desc` |
|---|---|---|---|---|---|---|
| `String` | ✓ | ✓ | ✓ | ✓ | — | ✓ |
| `int`, `double` | ✓ | ✓ | ✓ | ✓ | — | ✓ |
| `int …Millis` (temporal) | ✓ | ✓ | ✓ | ✓ | — | ✓ |
| `DateTime` | ✓ | ✓ | ✓ | ✓ | — | ✓ |
| `bool` | ✓ | ✓ | `only(true)` / `only(false)` | — | — | ✓ |
| enum | ✓ | ✓ | — | — | — | ✓ (declaration index) |
| `int?`, `double?`, `String?` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |

`isNull()` / `isNotNull()` exist on every field kind: on a non-nullable kind
they are constant (never / always true), so a `—` only means "not meaningful
here", not "not available".

```dart
// "listings of seller X, most recently refreshed first"
final filter = ListingFields.sellerId.equals('seller-1');
final sort = ListingFields.lastRefreshedAtMillis.desc();

// "offers priced below Y" — a range with both bounds inclusive
ListingFields.price.inRange(0.0, 250.0);

// "scrape targets due now" — nullable millis; a null never matches
ListingFields.nextRefreshAtMillis.lessOrEqual(now);

// "listings by status" — a closed set of enum members
ListingFields.status.oneOf({Status.live, Status.reserved});

// booleans have no ordering, so truth is a membership of one
ListingFields.isAvailable.only(true);
```

Three behaviours worth knowing:

- **A null never satisfies an ordering.** `lessThan`, `lessOrEqual`,
  `greaterThan`, `greaterOrEqual` and `inRange` need a present value;
  `nextRefreshAtMillis.lessOrEqual(now)` does not select a listing whose
  millis were never set. Absence is `isNull()` / `isNotNull()`'s business.
- **Null sorting is explicit.** `asc()` / `desc()` take
  `nullsFirst:` (default `false`, nulls last) and the placement holds in
  **both** directions — it is never flipped by `descending`.
- **`bool` and enums really order.** `false` sorts before `true`; an enum sorts
  by declaration index, so `Status.draft` precedes `Status.live` precedes
  `Status.archived`. (Both used to compare equal to everything, leaving the
  list unsorted.) An enum has no `lessThan`-family *filter*: its ordering is a
  sort concern, and filtering a closed kind is a membership question
  (`oneOf`).

### `int …Millis` is a temporal value

A field named `…Millis` (`lastRefreshedAtMillis`, `nextRefreshAtMillis`) holds
an **epoch-millisecond instant**, not a plain number. It takes the ordering
family unchanged — `lessOrEqual(now)` and `inRange(from, to)` compare the
instant numerically — and the name is the contract: a query reads as a time
comparison, and the field stays wire-compatible as an `int`.

## In-memory evaluation

The generated fields produce `ZorphyFilter` / `ZorphySort` values. The
in-memory query extension on `Iterable` consumes the separate `Filter` / `Sort`
types from `zorphy_annotation/lib/src/query`, so evaluate a generated filter
with `where(filter.matches)` and order with `sortByPrice.sort(...)`:

```dart
final results = sortByPrice.sort(products.where(filter.matches));
```

## Reading fields off a concrete value

A non-generic archetype emits a `descriptor` you can read fields from. A
generic archetype (one with type parameters) does **not** emit a `descriptor`,
so read its fields through the generated `<Entity>Fields` selectors instead.

```dart
@ZorphyValue()
abstract class $CreateParams {
  String get data;
  String? get params;
}

final dataField = CreateParams.descriptor.fields.firstWhere((f) => f.name == 'data');
// or the typed selector: CreateParamsFields.data
```
