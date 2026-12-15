---
title: Composite Principal Keys
---

An entity's principal key is normally one field: `@ZorphyEntity(principalKey:
#id)`. When identity is a tuple, declare an ordered list instead:

```dart
@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class $Listing {
  String get sellerId;
  String? get sku;
  double get price;
}
```

The order is the identity: it is the order `encodeKey`, `keyDigest` and
`validateKey` walk, so an unordered identity could not round-trip a digest.

## The generated key type

A composite entity gets a record typedef in declaration order:

```dart
typedef ListingKey = ({String sellerId, String? sku});
```

A record brings structural equality, a stable `hashCode` and `const`
construction for free, so a key works in a `Set` or a `Map` unaided. The
generated descriptor implements `ZorphyCompositeKeyDescriptor<Listing,
ListingKey>`, so `decodeKey` is statically typed:

```dart
final key = Listing.descriptor.encodeKey(listing);   // {sellerId: …, sku: …}
final digest = Listing.descriptor.keyDigest(listing); // transport-safe
final decoded = Listing.descriptor.decodeKey(key);    // BoundaryOk<ListingKey>
```

`keyDigest` is length-prefixed and order-bound: it is built from component
names and values only (never `Object.hashCode`, which is seeded per process),
so it is stable across isolates and runs and two entities with swapped
components never collide. `validateKey` returns a `BoundaryErr` naming each
missing component; with the example above only the nullable `sku` can be
missing, so it reports `/sku` (code `missing_principal_key`). A non-nullable
component cannot be absent from a constructed entity; `decodeKey` reports
`/sellerId` when the wire map itself is incomplete.

A scalar key stays a `ZorphySingleKeyDescriptor` with `principalKeyField` and
`principalKeyOf`; generic code that accepts either form takes
`ZorphyEntityDescriptor` and uses `encodeKey` / `keyDigest`.

## From the CLI

```bash
zorphy create -n Listing --principal-key sellerId,sku \
  --field sellerId:String --field sku:String
```

The comma-separated value is the ordered component list.
