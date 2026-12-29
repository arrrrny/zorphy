---
name: zorphy
description: Generate Zorphy v3 archetypes with declarative identity, union variants, patches, and wire codecs.
version: 1.0.0
author: zorphy
---

# Zorphy

Load this when generating or updating Zorphy v3 archetype declarations.

Zorphy turns small, readable Dart definitions into fully featured, immutable
data classes. You declare a class with exactly one zero-toggle archetype and
its fields; Zorphy generates the concrete class, equality, the wire codecs, the
patch surface, a reflection-free descriptor, mock data, and more. There are no
presets and no feature flags to enable — the archetype names what the class is.

## Overview

- Creating or updating zero-toggle Zorphy v3 archetype declarations
- Modeling entities, values, unions, state, and replay-safe intents
- Generating concrete classes, patches, descriptors, lenses, and wire codecs
- Defining nested, generic, or enum-backed models
- Querying entities with typed filters/sorts over their indexes

## Inputs

- Class name and one `archetype` (`entity`, `value`, `union`, `state`, `intent`)
- Entity `principalKey` (one field or an ordered list), repeatable `field`, repeatable `index`
- Union `variant` inputs such as `CreditCard:cardNumber:String`, and the `discriminator` (default `kind`)
- Explicit `replaySafe` decision for intents, and the `identity` fields its digest covers
- Target output directory

## Outputs

- One zero-toggle archetype annotation and a colocated `part '<library>.zorphy.dart';`
- Concrete immutable classes, patches, descriptors, lenses, and wire codecs
- Mock data and wire fixtures per archetype (generic archetypes are skipped)
- No preset or feature toggles — the archetype names what the class is

## Quick Start

CLI (from a project that depends on `zorphy_annotation` and lists `zorphy` under `dev_dependencies` — `dart run zorphy` alone only resolves inside the `zorphy` package itself):

```bash
dart run zorphy:zorphy_cli create -n Product --archetype entity --principal-key id --field title:String
dart run zorphy:zorphy_cli create -n PaymentMethod --archetype union --variant CreditCard:cardNumber:String
dart run zorphy:zorphy_cli list
```

MCP — arguments are a JSON object, not CLI flags:

```jsonc
// zorphy MCP server
{ "name": "create_entity",
  "arguments": {
    "name": "Product",
    "archetype": "entity",
    "principalKey": "id",
    "fields": [{ "name": "title", "type": "String" }] } }

// v2 -> v3 codemod (dry-run unless apply is true)
{ "name": "migrate_v3",
  "arguments": { "path": "lib", "apply": false } }
```

## Setup

```yaml
# pubspec.yaml
dependencies:
  zorphy_annotation: ^3.11.8
dev_dependencies:
  zorphy: ^3.11.8
  build_runner: ^2.17.1
```

If your code keeps a `@JsonKey` annotation or generates an enum with wire names
(`zorphy enum` members written `member:wire`), also add `json_annotation` to your
own dependencies and import it where the annotation is used;
`zorphy_annotation` no longer depends on or re-exports it (#1027).

```bash
dart pub get
dart run build_runner build   # generates one colocated <library>.zorphy.dart per library
```

`zorphy build` runs the same build over the project and `zorphy watch` regenerates
on change. There is no conflicting-output cleanup step to pass.

## Workflow

1. Choose the archetype that describes what the class is (exactly one).
2. Declare fields, principal identity (one field or an ordered list), union
   variants, or intent identity/replay-safety — without any toggle.
3. Run `dart run build_runner build` (or `zorphy build` / `zorphy watch`).
4. Use the generated concrete type: the constructor, `copyWith`, the
   `<Name>Patch` (`diff`/`apply`), the `<Name>.descriptor`, and `fromWire` /
   `toWire`.

## The five archetypes (v3)

A class carries exactly one archetype. Polymorphism is declared by
`implements $Parent`; an open hierarchy lists its cross-library variants with
`explicitSubTypes`.

### `@ZorphyEntity` — identity-bearing data

```dart
part 'user.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
  String get name;
  int get age;
  String? get email;
}
```

You get a concrete `User`, `==`/`hashCode`/`toString`, `copyWith` (an omitted
argument keeps the current value; an explicit `null` clears a nullable field
through a sentinel), a `UserPatch`, `User.descriptor`, and the wire codecs.

### `@ZorphyValue` — identity-free value

```dart
part 'money.zorphy.dart';

@ZorphyValue()
abstract class $Money {
  int get cents;
  String get currency;
}
```

A value has no principal key and no patch; it gets its own descriptor family for
comparison and serialization.

### `@ZorphyUnion` — a closed set of variants

```dart
part 'payment_method.zorphy.dart';

@ZorphyUnion()
abstract class $PaymentMethod {
  String get displayName;
  double get amount;
}

@ZorphyEntity()
abstract class $CreditCard implements $PaymentMethod {
  String get cardNumber;
}
```

A union root re-emits a redirecting `const factory` per variant, so you can
construct a variant through the root — and with Dart 3 dot-shorthand the static
type need not name the union at all:

```dart
final method = PaymentMethod.creditCard(); // through the root
PaymentMethod other = .creditCard();       // dot-shorthand
```

### `@ZorphyState` — an open hierarchy / state root

```dart
part 'attachment.zorphy.dart';

@ZorphyState(explicitSubTypes: [$FileAttachment, $LinkAttachment])
abstract class $Attachment {
  String get name;
  String get mimeType;
}
```

Use a state root for an open hierarchy whose variants may live in other
libraries (list them with `explicitSubTypes`); same-library siblings are
inferred. The root stays base-open while still enabling polymorphic wire
dispatch.

### `@ZorphyIntent` — a replay-safe command

```dart
part 'scrape_page.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class $ScrapePageIntent {
  String get target;
  @ZorphyField(includeInDigest: false)
  String get sessionToken;
}
```

An intent emits `intentDigest()`, the durable identity a replay is keyed on
(and persists). `replaySafe` marks it safe to replay; `identity` narrows the
digest to named fields. A `@ZorphyRedacted` field is rejected from the digest
(`ZORPHY_E010`) unless excluded via `includeInDigest: false` or `identity`.

## Polymorphism and wire dispatch

- A closed union is a `@ZorphyUnion()` root with concrete variants implementing
  it; the root gets redirecting factories and dot-shorthand constructors.
- An open hierarchy is a `@ZorphyState()` root; same-library siblings are
  inferred, cross-library variants are listed with `explicitSubTypes`.
- Dispatch is keyed on the `kind` discriminator by default (`@ZorphyUnion` /
  `@ZorphyState` `discriminator`); a missing or unknown tag is a `BoundaryErr`,
  never a throw.
- A sealed root makes the hierarchy closed; without an explicit closed
  declaration the root stays `abstract`. Variants of a union are constructible
  through the root, so a caller need not import the variant.

## Identity, indexes, and composite keys

`@ZorphyEntity(principalKey: ...)` takes ONE field (scalar id, e.g. `#id`) or an
ORDERED LIST (a composite identity, e.g. `[#sellerId, #sku]`). The identity is
then one typed value — a record — not a map of loose components.

### Declared indexes: `@ZorphyIndex` (#996)

`@ZorphyIndex` is a repeatable CLASS annotation on an `@ZorphyEntity`. Its
positional argument is one field (`#price`) or an ordered component list
(`[#sellerId, #channel]`); `unique:` defaults to `false` and `name:` overrides
the default member name (the camel-joined component names).

```dart
@ZorphyEntity(principalKey: [#sellerId, #sku])
@ZorphyIndex([#sellerId, #channel])
@ZorphyIndex([#sellerId, #sku], unique: true, name: 'identity')
abstract class $Listing {
  String get sellerId;
  String get sku;
  String get channel;
}
```

Generation emits:

- `ListingIndexes` (`abstract final class`) with one `static const
  ZorphyIndex<Listing>` per index, in declaration order, plus `all`; each entry
  carries the ordered `ZorphyField` components and the `unique` flag.
- `Listing.descriptor.indexes`, returning `ListingIndexes.all` (an empty const
  list when the entity declares none).

`zorphy validate` reports an index component the entity does not declare as a
`ZORPHY_E007` error, and an `equals` query on a field no index covers as a
`ZORPHY_W001` warning carrying a `--> fix:` hint. `ZORPHY_E007` also covers an
empty index, a repeated component, and an index declared on a subtype (indexes
are root-only). An identity component counts as covered, and a composite index
covers only its leading component. Indexes are declarations, not data: nothing
on the wire changes. A `unique` index seeds its `int`, `num` and `double`
components linearly in the mock seed so distinct seeds do not collide on those;
a `bool` or enum component keeps its natural cycle (a hint on a unique component
is ignored), and a `String` component already interpolates the seed.

### Composite principal keys (zorphy#997)

```dart
@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class $Listing {
  String get sellerId;
  String? get sku;
}
```

The generated surface:

- `typedef ListingKey = ({String sellerId, String? sku});` in declaration order,
  and `Listing extends ZorphyEntityBase<ListingKey>` — a record has structural
  equality and a stable `hashCode`, so a key works in a `Set` or a `Map` unaided.
- `Listing.descriptor.encodeKey(entity)` → the component map
  (`{'sellerId': …, 'sku': …}`), the wire form; `decodeKey(map)` → the typed
  `ZorphyBoundaryResult<ListingKey>`, a `BoundaryErr` naming
  `FieldViolation(path: '/sellerId', …)` when a component is missing or
  ill-typed.
- `ListingFields.key`:
  - `equals(sellerId: 's', sku: 'k')` — every component is a REQUIRED named
    parameter, so a partial key is a compile error, never a widened query;
  - `isIn([(sellerId: 's', sku: 'k')])`;
  - `asc()` / `desc()` — a `ZorphyKeySort` ordered lexicographically by the
    declared component order.
- `ListingMockData.single(key: (sellerId: 's', sku: 'k'))` pins the whole
  identity instead of guessing which seed produced it.

A single-field `principalKey: #id` keeps its scalar `Id` type and
`ZorphySingleKeyDescriptor`; nothing above applies to it.

## Domain booleans

The no-boolean-flags lint (`ZORPHY_LINT_NO_BOOL_FLAGS`) flags behavioral mode
switches and lifecycle flags modelled as booleans on `@ZorphyState`,
`@ZorphyUnion`, `@ZorphyIntent`, and polymorphic subtypes:

- **Lifecycle flags** on `@ZorphyState` / `@ZorphyUnion` (`isLoading`,
  `isFetching`, `isCreating`, `isUpdating`, `isDeleting`, `hasError`,
  `isError`) must be modelled as `AsyncSlice<T>` variants or polymorphic
  subtypes.
- **Behavioral switches** on `@ZorphyIntent` or polymorphic variants (`isRetry`,
  `silent`, `noCache`, `force*`, `skip*`, `bypass*`) must be distinct polymorphic
  subtypes.
- **Escape hatch:** `@ZorphyDomainBool()` exempts genuine domain booleans, on
  either declaration form — an abstract getter (`@ZorphyDomainBool() bool get
  inStock;`) or a real field (`@ZorphyDomainBool() final bool inStock;`).
  Genuine domain booleans on `@ZorphyEntity` / `@ZorphyValue` (like `inStock`,
  `enabled`) are permitted by default.

The rule runs on the resolved hierarchy IR and appends each hit to its
diagnostics; the shared-part builder rejects any error diagnostic before
writing output, so a flagged hierarchy fails the real generation run.

## Patching (v3)

Every entity/value archetype gets a `<Name>Patch` — there is no toggle to turn
it off. A patch is produced by `diff` and applied with `apply`.

```dart
final patch = UserPatch.diff(user, User(id: 'u1', name: 'Alice', age: 32, email: 'a@example.com'));
final patched = patch.apply(user);

final combined = patchA.compose(patchB); // left-to-right
final undo = patch.invert(before);        // captures prior values
final next = patch.applyIfPresent(current); // == current (identical) when isEmpty
```

A generated patch carries the three-way-merge surface: `changedPaths` (the JSON
pointers it touches, nested patches expanded to leaf paths),
`conflictingPaths(other)` (including ancestor overlaps), and
`composePatches(next)` (the three-way-merge name for `compose`).

```dart
final mine = ProfilePatch.diff(base, localEdit);
final theirs = ProfilePatch.diff(base, remoteEdit);
final conflicts = mine.conflictingPaths(theirs);
final merged = conflicts.isEmpty ? mine.composePatches(theirs).apply(base) : resolveConflict(base, mine, theirs);
```

Empty patches are free: an empty patch returns the target itself, so a no-change
refresh costs no allocation — use `applyIfPresent` in refresh loops.

Collection deltas address elements individually by principal key instead of
replacing the whole list:

```dart
final delta = ListPatchDelta.diffKeyed(previous, next, keyOf: (offer) => offer.id);
delta.ops;          // element-level upsert/remove steps
delta.changedPaths; // {'/offer-10'}
delta.apply(previous); // == next
```

`MapPatchDelta` follows the same rule with the entry key as the token. A
whole-list replacement is the fallback, not the rule; a reordering costs one
upsert per moved element, and element deltas are positional on the wire, so two
deltas derived from the same base merge only while neither changes the list
length.

The `ZorphyPatch<T>` contract every patch implements, purely additive:

```dart
abstract interface class ZorphyPatch<T> {
  bool get isEmpty;
  bool get isNotEmpty;
  T apply(T target);                      // never mutates target
  ZorphyPatch<T> compose(covariant ZorphyPatch<T> next);
  ZorphyPatch<T> invert(T before);        // undo THIS patch, knowing the prior value
  Map<String, Object?> toWire();
}
```

An EMPTY patch must be a zero-copy no-op — `apply` returns the target itself,
not a copy. Laws: empty-patch identity (`empty.apply(x)` is `identical` to `x`);
composition order (`compose(next).apply(x) == next.apply(apply(x))`); `compose`
is associative; `invert` round-trip (`p.invert(x).apply(p.apply(x)) == x`).

`PatchValue<V>` is one field's contribution: `PatchUnchanged` (leave the field
alone) or `PatchSet` (set it — `null` is a legal value, so `isSet` distinguishes
it from unchanged, not `valueOrNull == null`). `PatchNested<Sub, SubPatch>` wraps
a nested patch so a parent field can declare a precise nested patch type while
behaving like a plain `ZorphyPatch<Sub>`; `compose` unwraps a `PatchNested` of
the same `Sub` before delegating. `ListPatchOp<E>` / `MapPatchOp<K, V>` are
sealed per-field edit operations — switch over them exhaustively; `apply`
always returns a FRESH collection and never mutates its target.
`ListPatchOp.replaceAll` stores the collection BY REFERENCE, so pass a snapshot
if you keep a handle on the original. Equality is exact-type across these:
`PatchSet<int>(1)` and `PatchSet<num>(1)` are never equal in either direction.

## Wire codecs (v3 trust boundary)

A v3 hierarchy has exactly ONE wire entry point per direction — `fromWire` to
decode untrusted data, `toWire` to encode it. There is no JSON toggle and no
`fromJson`/`toJson` on the archetype surface.

```dart
final result = Notification.fromWire(jsonDecode(body) as Map<String, Object?>);
switch (result) {
  case BoundaryOk(:final value):
    handle(value);                     // OrderNotification or PriceDropNotification
  case BoundaryErr(:final violations):
    log(violations.map((v) => '${v.path}: expected ${v.expected}, got ${v.actual}'));
}
```

`BoundaryCodecEmitter` emits those members from the resolved hierarchy IR:

- a **dispatch node** (the sealed root, or an abstract intermediate) resolves
  `raw[discriminatorKey]` — `kind` by default — against the tags of the concrete
  leaves BELOW it, and delegates to the matching leaf's `fromWire`. A missing or
  unknown tag is a `BoundaryErr` carrying one `FieldViolation` at
  `/<discriminatorKey>` whose `expected` names the accepted tags; it never throws.
- a **leaf** decodes each field through a total `is` test, collecting EVERY
  failure into one `BoundaryErr` before it returns, and passes the decoded values
  to `fromTrusted`. Its `toWire` re-injects the discriminator, so a round-trip
  dispatches back to the same leaf.
- **nested values** recurse: a `List<Contract>` or `Map<String, Contract>` field
  calls the element's own `fromWire` and re-paths its violations under the
  parent pointer, so a bad field inside the second element reports
  `/children[1]/contractId`.

Both directions take the same two optional named knobs, so a codec that decodes
untrusted input can encode under the identical policy:

```dart
Notification.fromWire(raw, mode: ZorphyWireMode.strict, maxDepth: 64);
value.toWire(maxDepth: 64);          // throws StateError('max_depth_exceeded: …')
```

- `mode` — `ZorphyWireMode.tolerant` (the default) ignores an additive key a
  newer server schema wrote; `strict` rejects it with a `FieldViolation` whose
  `code` is `'unknown_field'`, at an RFC 6901-escaped pointer.
- `maxDepth` — bounds the recursion in BOTH directions. Exceeding it on decode
  answers a `BoundaryErr` carrying `code: 'max_depth_exceeded'`; on encode it
  throws a `StateError` naming the same code. Dispatch (choosing a leaf) costs
  NO depth: only a field, list element or map value does.
- A **generic** codec's parameter functions carry the policy — a decoder is
  `Function(raw, {mode, depth, maxDepth})` and an encoder
  `Function(value, {depth, maxDepth})` — so a recursive generic codec forwards
  the bound instead of re-entering at depth 0.

A `DateTime` is an ISO-8601 string on the wire, `double` accepts an `int` (a
JSON `1` is a legal `1.0`), and an absent nullable field is a null value, not a
violation. Nothing is an `as`-cast, so arbitrary corrupt maps cannot raise
`TypeError` or `CastError` — the whole point of the boundary. The emitted
library imports `package:zorphy_annotation/zorphy_annotation.dart` (where
`ZorphyBoundaryResult`/`BoundaryOk`/`BoundaryErr`/`FieldViolation` live), and
the helper specs are emitted ONCE per library — a second copy is a
duplicate-definition error. The same knobs apply through the descriptor:
`d.toWire(entity)` / `d.fromWire(wire, mode: ZorphyWireMode.strict)`.

## Descriptors

`<Name>.descriptor` is a `ZorphyEntityDescriptor<Name>`: a generic runtime seam
over a generated entity. Dart AOT has no `dart:mirrors`, so a generic container
(a store, a document, an outbox) cannot discover an entity's principal key,
fields, diff or codec from the type alone; the descriptor makes that possible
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

A composite key returns a `ZorphyCompositeKeyDescriptor`; a single-field key
returns a `ZorphySingleKeyDescriptor`. A `@ZorphyValue` has no identity and no
patch, so it gets its own descriptor family.

## Queries: fields, filters, sorts

`<Name>Fields` carries a `ZorphyField` per field. Each field builds a
`ZorphyFilter` / `ZorphySort` through its own methods (`equals`, `lessThan`,
`contains`, …), and the generated `<Name>Filter` / `<Name>Sort` values compose
into a query.

```dart
final filter = UserFields.name.equals('Alice') & UserFields.age.greaterThan(30);
final sort = UserFields.age.desc;
```

The generated fields produce `ZorphyFilter` / `ZorphySort` values. For a
composite key, `Fields.key` is the typed identity: `equals` takes every
component as a REQUIRED named parameter (a partial key is a compile error),
`isIn` takes a list of whole keys, and `asc()`/`desc()` sort lexicographically
by the declared component order. A field no index covers is a `ZORPHY_W001`
warning from `zorphy validate`.

## Mocks and fixtures

Every generated archetype comes with deterministic test data: a `<Name>MockData`
class and, for entities and intents, a `<Name>WireFixtures` class. Generic
archetypes and their descendants are skipped by the emitter, so they do not
receive these classes. Nothing is random and nothing reads a clock, so the same
seed yields the same value on every run and every machine.

```dart
final product = ProductMockData.single(seed: 3);
final many = ProductMockData.list(count: 10);
final patch = ProductMockData.samplePatch();
```

`single({seed, depth})` builds the entity through `fromTrusted`, recursing into
nested contracts at `depth + 1` (depth 8 is allowed; the guard throws at 9).
`list(count:)` walks `single(seed: index)` in order. For a polymorphic root,
`single` rotates over the concrete leaves (`seed % leaves.length`), so a list is
heterogeneous and each element's principal key is unique. `<Name>WireFixtures`
gives the boundary side: `validMap({seed})` is a wire map the codec accepts, and
`corruptMaps()` returns malformed maps for negative tests.

A seed is derived from `(seed, field name, field type)`; a `@ZorphyMock`
annotation on a field overrides what that field receives:

```dart
@ZorphyValue()
abstract class $Account {
  String get id;

  @ZorphyMock(preset: 'email')
  String get email;

  @ZorphyMock(example: 'acct_0001')
  String get externalId;
}
```

The reserved presets are `email`, `uuid`, `price` and `url`
(`ZorphyMockPresets`). An unknown preset name falls back to the type-derived
default, and a fitting `example:` takes precedence over a preset (both are only
used when they fit the declared type). The hint changes only the seeded value,
never the generated shape. Determinism rules: every value is a pure function of
`(seed, field name, field type)`; per-field offsets come from the field NAME,
not `Object.hashCode` (which is seeded per process); a union root seeds each
leaf through that leaf's own `MockData.single`.

## Redaction and field control

`@ZorphyRedacted()` keeps a field out of `toString()` output — a bearer secret
would otherwise reach a log line or a crash report through the generated string
representation:

```dart
@ZorphyValue()
abstract class $CookieRecord {
  String get name;

  @ZorphyRedacted()
  String get value; // a cookie's bearer secret
}
```

The generated `toString()` prints `<redacted>` for that field. The annotation
affects `toString()` ONLY: the field keeps its wire form (`toWire`/`fromWire`),
its equality and `hashCode`, its `copyWith`/`copyWithField` behavior, and its
patch semantics and `changedPaths`. Redaction is a display concern; changing the
wire contract to hide a value would break persistence and sync.

On an intent, a secret never enters the identity digest: a `@ZorphyRedacted`
field is rejected from `intentDigest()` (`ZORPHY_E010`) unless excluded
explicitly — via `@ZorphyField(includeInDigest: false)` (keeps the field on the
wire so a crash-recovery checkpoint still restores it, while the digest ignores
it) or by `@ZorphyIntent(identity: [...])` narrowing the digest to named fields.

Related field control:

- `@ZorphyField(ignore: true)` removes a field from the wire surface instead,
  while keeping it as a constructor field and patch member.
- `@ZorphyField(includeInDigest: false)` keeps a field on the wire but out of an
  intent's identity digest.
- `@ZorphyField(wireName: ...)` renames the wire key without changing the field.
- `@ZorphyMock(preset: ...)` / `@ZorphyMock(example: ...)` seeds a mock value
  (see Mocks and fixtures).

## Enums

Enums are declared with the `zorphy enum` CLI or the `create_enum` MCP tool:

```bash
dart run zorphy:zorphy_cli enum -n UserStatus --member active --member inactive --member suspended
```

```jsonc
// zorphy MCP server
{ "name": "create_enum",
  "arguments": { "name": "UserStatus", "values": ["active", "inactive", "suspended"] } }
```

Members can carry wire names (`member:wire`), which needs `json_annotation` and
a `@JsonKey` on the consuming side (see Setup). An enum used as a field type is
serialized through the wire codecs like any other field type.

## Generics

Generic archetypes are supported:

```dart
part 'result.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Result<T> {
  String get id;
  bool get success;
  T? get data;
  String? get errorMessage;
}
```

The emitter handles generic declarations, but generic archetypes and their
descendants are skipped by the mock-data and wire-fixture emitters, so they get
no `<Name>MockData` / `<Name>WireFixtures` classes. The codec parameter
functions carry the wire policy (see Wire codecs) so a recursive generic codec
forwards the depth bound instead of re-entering at depth 0.

## Best practices (v3)

- Use exactly one archetype per class; polymorphism is `implements $Parent`.
- Declare identity with `principalKey` — one field, or an ordered list for a
  composite record key.
- Declare indexes with `@ZorphyIndex` on the root only; components must be
  declared fields, and a composite index covers only its leading component.
- Model lifecycle and behavioral switches as `AsyncSlice` variants or
  polymorphic subtypes; use `@ZorphyDomainBool()` only for genuine domain
  booleans.
- Produce patches with `diff` and apply them with `apply`; use `applyIfPresent`
  for no-op-free refresh loops and route `conflictingPaths` to resolution
  before composing.
- Decode untrusted data with `fromWire` under an explicit `ZorphyWireMode` and
  `maxDepth`; never `as`-cast untrusted maps.
- Pin whole identities with `MockData.single(key: …)` for composite keys.
- Keep redaction a display concern (`@ZorphyRedacted`); use
  `@ZorphyField(ignore: true)` only when a field must leave the wire.

## File structure

```
lib/src/domain/entities/
├── user/
│   ├── user.dart
│   └── user.zorphy.dart
├── payment_method/
│   ├── payment_method.dart
│   ├── credit_card/
│   │   └── credit_card.dart
│   ├── pay_pal/
│   │   └── pay_pal.dart
│   └── bank_transfer/
│       └── bank_transfer.dart
└── enums/
    ├── index.dart
    └── user_status.dart
```

Each archetype library carries its own colocated `<library>.zorphy.dart` part;
that generated file is the only generated sibling — there is no separate
JSON/serialization part.

## Migrating off the legacy surface

The legacy preset/JSON-toggle form is gone from v3. To convert existing code,
run the sanctioned codemod — the MCP `migrate_v3` tool or the CLI — then
`zorphy validate` and `dart analyze`. The codemod rewrites declarations onto the
zero-toggle archetypes and the colocated part; any hand-written v2-style surface
must be re-declared on the archetypes rather than patched.
