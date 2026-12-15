---
title: Schema Versioning and Wire Migrations
---

A persisted wire map outlives the class that wrote it. `@ZorphyEntity` carries
the schema version of its wire envelope and an optional upcaster chain that
upgrades an older map before decoding:

```dart
@ZorphyEntity(
  principalKey: #id,
  schemaVersion: 2,
  migrateWireName: #_upgradeListing,
)
abstract class $Listing {
  String get id;
  String get channel; // added in v2
}

Map<String, Object?> _upgradeListing(Map<String, Object?> raw, int fromVersion) {
  if (fromVersion >= 2) return raw;
  return {...raw, 'channel': 'unknown'};
}
```

`schemaVersion` defaults to `1`. The upcaster named by `migrateWireName`
receives the raw map and the version it was persisted at, and returns the map at
`schemaVersion`. The generator reads the symbol form; a `migrateWire` tear-off
is not propagated to the generated codec.

## When the upcast runs

Inside `fromWire`, BEFORE the `ZorphyWireMode` policy is applied, on every
decode path:

- the static `Listing.fromWire(raw, mode: …)`;
- `Listing.descriptor.fromWire(raw, mode: …)`;
- any generated codec that delegates to either.

So a `strict` decode of a v1 row is upgraded to v2 first and then checked for
unknown keys against the v2 contract.

`schemaVersion` is a reserved wire key. If an entity declares a field named
`schemaVersion`, the generated codec treats it as an ordinary field: envelope
handling and the upcaster are skipped on both decode paths, so older rows are
not migrated. Do not name a payload field `schemaVersion`.

## The descriptor view

`Listing.descriptor.schemaVersion` and `Listing.descriptor.migrateWire` expose
the same values, so a generic store can report the version it decoded and apply
the upcast without naming the type.

## Practical rules

- Add a `schemaVersion` bump and an upcaster in the same PR that changes a
  persisted field.
- Keep the upcaster pure and total: it may see any older version, not just
  `schemaVersion - 1`.
- Never delete a field's decode path while persisted rows still carry it;
  upcast first, then map.
