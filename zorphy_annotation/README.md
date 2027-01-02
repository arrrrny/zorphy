# Zorphy Annotation

**The runtime and annotation contract for Zorphy 3: five zero-preset
archetypes, typed field descriptors, boundary results, patches and the
reflection-free entity descriptor.**

This package carries no generator. It defines what you write in your source
(`@ZorphyEntity`, `@ZorphyValue`, …) and the runtime types the generated code
calls into. The generator is [`zorphy`](https://pub.dev/packages/zorphy).

Part of the Zorphy 3 line (`zorphy_annotation`, `zorphy`, `zorphy_migrator`),
version-locked and shipped together. Docs:
[zuraffa.com/zorphy](https://zuraffa.com/zorphy/).

## Install

```yaml
dependencies:
  zorphy_annotation: ^3.11.10

dev_dependencies:
  zorphy: ^3.11.10
  build_runner: ^2.4.0
```

`zorphy_annotation` depends on `crypto` (the SHA-256 intent digest) and `meta`
only. If your code keeps a `@JsonKey` annotation or generates an enum with wire
names, add `json_annotation` yourself and import it where the annotation is
used (#1027).

## Archetypes

A class carries exactly ONE archetype that names what it IS. Every archetype
generates the same unconditional surface; what you pick changes the SEMANTICS,
never the feature set.

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'user.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
  String get name;
  int get age;
  String? get email;
}
```

| Archetype | Semantics |
| --- | --- |
| `@ZorphyEntity()` | an aggregate / event root with its own identity |
| `@ZorphyValue()` | an immutable value object with no identity |
| `@ZorphyUnion()` | a closed discriminated union of sibling variants |
| `@ZorphyState()` | a state node in a (possibly sealed) hierarchy |
| `@ZorphyIntent(replaySafe: …)` | a command / intent envelope replayed across a boundary |

Declarations are `abstract class $<Name>` (or `class $<Name>` for a concrete
variant); the generator emits the concrete `<Name>` with the `$` dropped.

## Archetype options

### `principalKey` — `ZorphyEntity` only

The identity field(s) of the entity root. A `Symbol` (`#id`) names one field; an
ordered `List<Symbol>` (`[#sellerId, #sku]`) names a COMPOSITE identity, read in
declaration order. Required on the root, inherited by subtypes (a subtype leaves
it unset).

```dart
@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class $Listing {
  String get sellerId;
  String? get sku;
  double get price;
}
```

A composite identity generates a record key type
(`typedef ListingKey = ({String sellerId, String? sku});`) and a
`ZorphyCompositeKeyDescriptor`. A scalar identity stays a
`ZorphySingleKeyDescriptor` with `principalKeyField` / `principalKeyOf`.

### `discriminator` — all archetypes, default `'kind'`

The wire field carrying the subtype tag during polymorphic dispatch.

### `explicitSubTypes` — all but `ZorphyUnion`, default `[]`

Subtypes the generator cannot infer from same-library declarations (typically
ones declared in another library). `ZorphyUnion` takes its variant set from the
`implements` clause.

### `replaySafe` — `ZorphyIntent` only, required

Whether replaying the intent is side-effect-safe. There is no default by
design; leaf subtypes may override it.

### `name` — `ZorphyIntent` only

The intent's DECLARED durable identity name, read into
`descriptor.intentName`. `null` means the generated class name.

### `schemaVersion` and `migrateWireName` — `ZorphyEntity` only

The wire envelope's schema version (default `1`) and an optional upcaster chain
that upgrades a persisted map from an older version before decoding:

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

Map<String, Object?> _upgradeListing(Map<String, Object?> raw, int from) =>
    from < 2 ? {...raw, 'channel': 'unknown'} : raw;
```

The upcaster runs inside `fromWire` BEFORE the wire-mode policy is applied, on
every decode path (static and descriptor). `migrateWireName: #_upgradeListing`
names the top-level function by symbol; this is the form the generator reads.

## Field annotations

### `@ZorphyField(wireName: …, ignore: …)`

Declares wire metadata for one field. `wireName` renames the wire key in both
directions; `ignore: true` keeps the field as a constructor field and a patch
member while excluding it from `toWire` / `fromWire`. A `@JsonKey(name: …)` is
recognized as a wire name too, but `@ZorphyField` wins when both are present.

### `@ZorphyMock(preset: …, example: …)`

A seed hint for generated mock data — it never changes what is generated.
Reserved presets: `email`, `uuid`, `price`, `url` (`ZorphyMockPresets`). A
fitting `example` takes precedence over a preset, and an unknown preset name
falls back to the type-derived default (there is no seed registry).

```dart
@ZorphyMock(preset: 'email')
String get email;
```

### `@ZorphyRedacted()`

Prints `<redacted>` in the generated `toString()` instead of the value. It
changes `toString()` ONLY: the field keeps its wire form, equality, `copyWith`
and patch semantics.

### `@ZorphyDomainBool()`

Exempts a genuinely domain-carrying `bool` from the
`ZORPHY_LINT_NO_BOOL_FLAGS` diagnostic on state / intent / variant nodes (a
behavioral flag such as `isLoading` should be a subtype, not a boolean). Works
on an abstract getter or a real field.

### `@ZorphyIndex(#a)` / `@ZorphyIndex([#a, #b], unique: true)`

Repeatable class annotation declaring an index on an entity. A `Symbol` or an
ordered `List<Symbol>` names the components, `unique` marks the index as a
uniqueness constraint, and an optional `name` overrides the default joined
component name. The generated `<Entity>Indexes` class holds one `static const
ZorphyIndex` per declaration, with `unique` emitted as index metadata
(`ZorphyIndex.unique`); the generator does not reject duplicate entities
itself, so the consuming store must enforce tuple uniqueness.
`<Entity>.descriptor.indexes` exposes the declarations in order.

## The generated surface

For `abstract class $User` the generator emits into the colocated
`<library>.zorphy.dart` part:

- **`User`** — the concrete immutable class with `copyWith`, `copyWithField`,
  `==`, `hashCode`, `toString`, `fromTrusted`, `toWire` and `fromWire`.
- **`UserPatch`** — extends `PatchBase<User, User$>` with `diff`, `apply`,
  `compose`, `invert` and `changedPaths`. A changed nested object is carried as
  a whole-value `PatchValue.set`, not a leaf-level sub-patch.
- **`UserFields`** — one `static const ZorphyField<User, T>` per payload field.
- **`User.descriptor`** — the `ZorphyEntityDescriptor<User>` seam.
- **`UserIndexes`** / **`UserKey`** — when indexes / a composite key are
  declared.

## Boundary results

`fromWire` decodes untrusted data into a `ZorphyBoundaryResult<T>` — a sealed
result that never leaks a raw `TypeError` or `CastError`:

```dart
final result = User.fromWire({'id': 'u1', 'name': 42, 'age': 'old'});

switch (result) {
  case BoundaryOk(:final value):
    print('ok: ${value.name}');
  case BoundaryErr(:final violations):
    for (final v in violations) {
      print('${v.path}: expected ${v.expected}, got ${v.actual}');
    }
}
```

`getOrThrow()` throws a `StateError` naming every violation; `fold`, `isOk` and
`valueOrNull` are the non-throwing paths. Each `FieldViolation` carries `path`
(a JSON pointer), `expected`, `actual` and an optional machine-readable `code`
(`'unknown_field'`, `'max_depth_exceeded'`, `'missing_principal_key'`, …).

`ZorphyWireMode` selects the schema-evolution policy on decode:

- `tolerant` (default) — ignore additive unknown keys from a newer schema.
- `strict` — reject any undeclared key as an `unknown_field` violation.

## Querying: `ZorphyField`, filters and sorts

`<Name>Fields` exposes one `ZorphyField<T, V>` per field: its `name`, resolved
`jsonKey`, JSON `pointer`, declared `wireName`, `ignore` flag, typed `get` /
`set` accessors, a `lens` bridge to `ZorphyLens`, and an `asObject` view for
heterogeneous registries.

```dart
final cheapAndNamed = ZorphyAnd<Product>([
  ProductFields.price.lessThan(100),
  ProductFields.name.contains('amp'),
]);

final matches = products.where(cheapAndNamed.matches);
final cheapestFirst = ProductFields.price.asc().sort(products);
```

Predicates come from extensions on the field type:

- equality: `equals`, `notEquals`, `isIn`, `oneOf`, `isNull`, `isNotNull`;
- comparable values: `lessThan`, `lessOrEqual`, `greaterThan`,
  `greaterOrEqual`, `inRange` (both bounds inclusive);
- nullable comparables: the same family, where `null` never matches;
- `bool`: `only(value)`;
- `String`: `contains(substring, caseSensitive:)`, `startsWith`;
- nesting: `nested(inner)` applies a predicate to a value or each element.

The predicate values are the sealed `ZorphyFilter<T>` hierarchy (`ZorphyEquals`,
`ZorphyNotEquals`, `ZorphyIn`, `ZorphyIsNull`, `ZorphyIsNotNull`,
`ZorphyLessThan`, `ZorphyLessThanOrEqual`, `ZorphyGreaterThan`,
`ZorphyGreaterThanOrEqual`, `ZorphyContains`, `ZorphyStartsWith`, `ZorphyAnd`,
`ZorphyOr`, `ZorphyNot`, `ZorphyNested`), and `ZorphySort<T>` orders by a field
with `nullsFirst` placement (`compare` for `List.sort`, `sort` for a sorted
copy). Filters serialize and decode, so a predicate can cross a wire and stay
typed.

## The entity descriptor

`<Name>.descriptor` is the generic, reflection-free seam over a generated
entity — a store or sync layer can address any entity without a `runtimeType`
switch, and it is valid under AOT:

```dart
final d = Listing.descriptor;
final key = d.encodeKey(listing);       // field name -> value, declaration order
final digest = d.keyDigest(listing);    // stable, order-bound identity digest
final ok = d.validateKey(listing);      // BoundaryErr names a missing component
final wire = d.toWire(listing);
final back = d.fromWire(wire, mode: ZorphyWireMode.strict);
final patch = d.diff(before, after);
```

It exposes `typeName`, `schemaVersion`, `migrateWire`, `principalKeyFields`,
`fields`, `indexes`, `fieldByPath`, `diff`, `applyPatch`, `toWire`, `fromWire`,
`conflictingPaths`, `composePatches`, `encodeKey`, `validateKey`, `keyDigest`,
`keyComponent` and `decodeKey`.

## Patches

A patch is a value implementing `ZorphyPatch<T>`: `isEmpty`, `apply`,
`compose` (left to right: `(a.compose(b)).apply(x) == b.apply(a.apply(x))`),
`invert(before)`, `toWire` and `changedPaths`. The extension
`ZorphyPatchAlgebra` adds `conflictingPaths` (the intersection at JSON-pointer
token boundaries), `composePatches` and `applyIfPresent` (a zero-copy no-op for
an empty patch).

Field changes are the sealed `PatchValue<V>`: `PatchUnchanged`, `PatchSet` and
`PatchDelta` (a collection delta with element pointers). `PatchNested` is a
`ZorphyPatch` that wraps a nested value's patch, not a `PatchValue` variant.
Collection deltas are expressed with `ListPatchOp` / `MapPatchOp`.

## Intent digests

An intent's identity is a pure function of its meaning.
`ZorphyIntentDigest.compute(intentName, fields)` returns the SHA-256 of a
canonical JSON payload (sorted keys, shortest round-trip numbers, no
insignificant whitespace); `canonicalJson` exposes that payload for diffing two
replays.

## Marker interfaces

Generated hierarchies implement marker bases so a type parameter can be
constrained to an archetype family: `ZorphyEntityBase<Id>`, `ZorphyStateBase`,
`ZorphyUnionBase`, `ZorphyIntentBase` and `ZorphyPolymorphicBase`. The intent
digest capability is opt-in (`ZorphyIntentDigestible`), with
`ZorphyIntentDigestCall` as the base-typed call.

## Migrating from v2

The legacy `@Zorphy()` / `@Zorphy2()` options (`generateJson`,
`generateCompareTo`, `generateCopyWithFn`, `lean JSON`, …) are gone. Run the
codemod:

```bash
dart run zorphy:migrate_v3 lib/          # dry-run preview
dart run zorphy:migrate_v3 lib/ --apply  # rewrite in place
```

Then regenerate with `dart run build_runner build`.

## Related packages

- [`zorphy`](https://pub.dev/packages/zorphy) — the generator, CLI and MCP server
- [`zorphy_migrator`](https://pub.dev/packages/zorphy_migrator) — the
  freezed / `@ExchangeableObject` codemod

## License

MIT.
