---
title: Declaring Indexes
---

`@ZorphyIndex` declares an index over an entity's fields. It is a repeatable
class annotation, and the generated descriptor exposes every declaration, so a
store, an outbox or a repository can bucket by an index without inventing its
own field list.

```dart
@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#price)
@ZorphyIndex([#sellerId, #sku], unique: true)
abstract class $Listing {
  String get id;
  String get sellerId;
  String get sku;
  double get price;
}
```

The components are declared as `Symbol`s: `#price` for one field, or an
ordered `List<Symbol>` for a composite index. `unique: true` marks the tuple
unique. An optional `name:` overrides the default name, which is the joined
component names (`sellerIdSku`).

## What is generated

For every declaration the generator emits a `static const` on
`<Entity>Indexes`:

```dart
abstract final class ListingIndexes {
  static const ZorphyIndex<Listing> price = ZorphyIndex<Listing>.define(
    name: 'price',
    fields: [ListingFields.price],
  );
  static const ZorphyIndex<Listing> sellerIdSku = ZorphyIndex<Listing>.define(
    name: 'sellerIdSku',
    fields: [ListingFields.sellerId, ListingFields.sku],
    unique: true,
  );
}
```

`Listing.descriptor.indexes` returns them in declaration order. At runtime a
`ZorphyIndex<T>` carries its `name`, its ordered `fields` (each a
`ZorphyField`), and its `unique` flag.

## From the CLI

`zorphy create` takes the same declarations as flags:

```bash
zorphy create -n Listing \
  --field sellerId:String --field sku:String --field price:double \
  --index price \
  --index sellerId,sku:unique
```

A `:unique` suffix marks the tuple unique; repeat `--index` per index.
