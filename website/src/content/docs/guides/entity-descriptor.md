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

Both family descriptors implement `ZorphyTypeDescriptor<T>`, so a registry that
only needs a type's name, fields or codec can accept that base and hold entities
and values together. A clean name is only unique within one library, so an
entity and a value can share one: reject the duplicate instead of letting the
second assignment silently replace the first.

```dart
final registry = <String, ZorphyTypeDescriptor>{};

void register(ZorphyTypeDescriptor descriptor) {
  final previous = registry[descriptor.typeName];
  if (previous != null && previous.runtimeType != descriptor.runtimeType) {
    throw StateError('duplicate descriptor name: ${descriptor.typeName}');
  }
  registry[descriptor.typeName] = descriptor;
}

register(Listing.descriptor);
register(UpdateAddressInput.descriptor);
```

The descriptor is emitted on every eligible node of a value hierarchy (a sealed
root, an intermediate and each concrete leaf) as `<Name>.descriptor`, falling
back to `valueDescriptor` and then `$$descriptor` when a member already occupies
the name. A generic node, a node below a generic ancestor, or a node with a
generic descendant gets none, and a `@ZorphyUnion` root keeps its own
`ZorphyUnionBase` family and gets none either.

## Why it matters for AOT

Nothing in the generated surface reads a runtime type name, so tree-shaking
cannot break the codec and `dart:mirrors` is never needed. A store can hold
`ZorphyEntityDescriptor<T>` and round-trip an entity it never names concretely.
