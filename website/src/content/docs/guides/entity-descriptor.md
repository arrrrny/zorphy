---
title: The Entity Descriptor
---

`<Name>.descriptor` is a `ZorphyEntityDescriptor<Name>`: a generic runtime seam
over a generated entity. Dart AOT has no `dart:mirrors`, so a generic container
(a store, a document, an outbox) cannot discover an entity's principal key,
fields, diff or codec from the type alone. The descriptor makes that possible
with no `runtimeType` switch and no reflective lookup.

```dart
final d = Listing.descriptor;

final key = d.encodeKey(listing);    // {sellerId: 1, sku: 23}, declaration order
final digest = d.keyDigest(listing); // stable, order-bound
final ok = d.validateKey(listing);   // BoundaryErr names a missing component
final wire = d.toWire(listing);
final back = d.fromWire(wire, mode: ZorphyWireMode.strict);
final patch = d.diff(before, after);
final next = d.applyPatch(before, patch);
```

## The surface

| Member | What it gives you |
| --- | --- |
| `typeName` | the clean generated name, e.g. `'Listing'` |
| `schemaVersion`, `migrateWire` | the wire envelope's version and upcaster |
| `principalKeyFields` | identity components, in declaration order |
| `fields` | every visible field, own first then ancestors' |
| `indexes` | declared `@ZorphyIndex` entries, in declaration order |
| `diff`, `applyPatch` | generic names for `<Entity>Patch.diff` / `apply` |
| `toWire`, `fromWire(mode:)` | generic names for the static codecs |
| `fieldByPath` | the field at a JSON pointer, or `null` |
| `conflictingPaths` | the exact conflict set of two patches |
| `composePatches` | three-way-merge name for `compose` |
| `encodeKey`, `decodeKey` | identity to and from its wire map |
| `validateKey` | non-null identity components, as a boundary result |
| `keyDigest` | canonical, transport-safe digest of the identity |
| `keyComponent` | one named identity component |

Field values are widened to `Object?` on read: a descriptor is heterogeneous by
construction. The generated `_<Name>Descriptor` supplies the typed extractors.

## Keyed descriptors

- `ZorphySingleKeyDescriptor<T>` (a scalar `principalKey: #id`) adds
  `principalKeyField` and `principalKeyOf`.
- `ZorphyCompositeKeyDescriptor<T, K>` (a `List<Symbol>` key) narrows
  `decodeKey` to the generated record type `K`.

Generic code that accepts either takes the base `ZorphyEntityDescriptor` and
uses `encodeKey` / `keyDigest`.

## Value descriptors

A `@ZorphyValue` has no identity and no patch, so it gets its own family
descriptor instead of the entity one: `<Name>.descriptor` is a
`ZorphyValueDescriptor<Name>` carrying the identity-free half of the surface —
`typeName`, `fields`, `toWire`, `fromWire(mode:)` and `fieldByPath`.

```dart
final d = UpdateAddressInput.descriptor; // ZorphyValueDescriptor<UpdateAddressInput>
final wire = d.toWire(input);
final back = d.fromWire(wire);
```

Both family descriptors extend `ZorphyTypeDescriptor<T>`, so a registry that
only needs a type's name, fields or codec can accept that base and hold entities
and values together:

```dart
final registry = <String, ZorphyTypeDescriptor>{};
registry[Listing.descriptor.typeName] = Listing.descriptor;
registry[UpdateAddressInput.descriptor.typeName] = UpdateAddressInput.descriptor;
```

The descriptor is emitted on every non-generic node of a value hierarchy (a
sealed root, an intermediate and each concrete leaf), while a `@ZorphyUnion`
root keeps its own `ZorphyUnionBase` family and gets none.

## Why it matters for AOT

Nothing in the generated surface reads a runtime type name, so tree-shaking
cannot break the codec and `dart:mirrors` is never needed. A store can hold
`ZorphyEntityDescriptor<T>` and round-trip an entity it never names concretely.
