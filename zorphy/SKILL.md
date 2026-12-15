---
name: zorphy
description: Generate Zorphy v3 archetypes with declarative identity, union variants, patches, and wire codecs.
version: 1.0.0
author: zorphy
---

## Overview

- Creating or updating zero-preset Zorphy v3 archetype declarations
- Modeling entities, values, unions, state, and replay-safe intents
- Generating concrete classes, patches, descriptors, and wire codecs
- Defining nested, generic, or enum-backed models

## Inputs

- Class name and `archetype` (`entity`, `value`, `union`, `state`, `intent`)
- Entity `principalKey`, repeatable `field`, and repeatable `index` inputs
- Union `variant` inputs such as `CreditCard:cardNumber:String`
- Explicit `replaySafe` decision for intents
- Target output directory

## Outputs

- One v3 archetype annotation and a colocated `part '<library>.g.dart';`
- Concrete immutable classes, patches, descriptors, lenses, and wire codecs
- No `generate*`, sealed/non-sealed, or JSON feature toggles

## Quick Start

CLI (from a project that depends on `zorphy_annotation` and lists `zorphy` under `dev_dependencies` — `dart run zorphy`
alone only resolves inside the `zorphy` package itself):

```bash
dart run zorphy:zorphy_cli create -n Product --archetype entity --principal-key id --field title:String
dart run zorphy:zorphy_cli create -n PaymentMethod --archetype union --variant CreditCard:cardNumber:String
dart run zorphy:zorphy_cli list
```

MCP — this repo's server registers `create_entity`, `list_entities`, and
`migrate_v3`. Arguments are a JSON object, not CLI flags:

```jsonc
// zorphy MCP server
{ "name": "create_entity",
  "arguments": {
    "name": "Product",
    "archetype": "entity",
    "principalKey": "id",
    "fields": [{ "name": "title", "type": "String" }]
  } }

// v2 -> v3 codemod (dry-run unless apply is true)
{ "name": "migrate_v3",
  "arguments": { "path": "lib", "apply": false } }
```

## Workflow

1. Choose the archetype that describes what the class is.
2. Declare fields, principal identity, or union variants without feature flags.
3. Run `dart run build_runner build --delete-conflicting-outputs`.
4. Use the generated concrete type and `fromWire` / `toWire` boundary codecs.

## Patterns

### Basic Entity

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'user.zorphy.dart';

@Zorphy()
abstract class $User {
  String get id;
  String get name;
  int get age;
  String? get email;
}
```

```dart
final user = User(id: '1', name: 'Alice', age: 30);
final updated = user.copyWith(name: 'Bob');
```

### Polymorphism: Sealed with explicitSubTypes

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'payment_method.zorphy.dart';

@Zorphy(
  generateJson: true,
  explicitSubTypes: [$CreditCard, $PayPal, $BankTransfer],
)
abstract class $$PaymentMethod {
  String get displayName;
  double get amount;
}

@Zorphy(generateJson: true)
abstract class $CreditCard implements $$PaymentMethod {
  String get cardNumber;
  String get expiryDate;
  @override
  String get displayName => 'Credit Card';
}

@Zorphy(generateJson: true)
abstract class $PayPal implements $$PaymentMethod {
  String get email;
  String get transactionId;
  @override
  String get displayName => 'PayPal';
}

@Zorphy(generateJson: true)
abstract class $BankTransfer implements $$PaymentMethod {
  String get accountNumber;
  String get routingNumber;
  String get bankName;
  @override
  String get displayName => 'Bank Transfer';
}
```

```dart
final payments = <PaymentMethod>[
  CreditCard(displayName: 'John', cardNumber: '****1234', expiryDate: '12/25', amount: 100),
  PayPal(displayName: 'Jane', email: 'jane@example.com', transactionId: 'txn_123', amount: 50),
];

for (final payment in payments) {
  payment.when(
    creditCard: (cc) => print(cc.cardNumber),
    payPal: (pp) => print(pp.email),
    bankTransfer: (bt) => print(bt.bankName),
  );
}
```

### Polymorphism: Non-Sealed

```dart
@Zorphy(
  generateJson: true,
  explicitSubTypes: [$FileAttachment, $LinkAttachment],
  nonSealed: true,
)
abstract class $$Attachment {
  String get name;
  String get mimeType;
  List<int> get bytes;
}

@Zorphy(generateJson: true)
abstract class $FileAttachment implements $$Attachment {
  String get filePath;
  int get fileSize;
  @override
  String get name => 'File';
}

@Zorphy(generateJson: true)
abstract class $LinkAttachment implements $$Attachment {
  String get url;
  String get title;
  @override
  String get name => 'Link';
}
```

### Type-Safe Switch

```dart
void processPayment(PaymentMethod method) {
  switch (method) {
    case CreditCard cc:
      print(cc.cardNumber);
      break;
    case PayPal pp:
      print(pp.email);
      break;
    case BankTransfer bt:
      print(bt.bankName);
      break;
  }
}
```

### Polymorphic JSON

```dart
final json = CreditCard(
  displayName: 'John',
  cardNumber: '1234',
  expiryDate: '12/25',
  amount: 100.0,
).toJson();

final restored = PaymentMethod.fromJson(json);
print(restored.runtimeType);
```

### Factory Pattern

```dart
@Zorphy(generateJson: true)
abstract class $Chat {
  String? get id;
  String get title;
  List<$$ChatMessage> get messages;
  DateTime get createdAt;
  DateTime? get updatedAt;

  static Chat create({required String title, List<$$ChatMessage>? initialMessages}) => Chat(
    title: title,
    messages: initialMessages ?? [],
    createdAt: DateTime.now(),
  );
}
```

```dart
@Zorphy()
abstract class $Order {
  String get orderId;
  String get customerId;
  List<$OrderItem> get items;
  double get total;

  static Order create({required String customerId, required List<$OrderItem> items}) {
    final total = items.fold(0.0, (sum, item) => sum + item.price * item.quantity);
    return Order(
      orderId: 'ORD-${DateTime.now().millisecondsSinceEpoch}',
      customerId: customerId,
      items: items,
      total: total,
    );
  }
}
```

### Nested Objects

```dart
@Zorphy()
abstract class $Address {
  String get street;
  String get city;
  String get state;
  String get zipCode;
}

@Zorphy()
abstract class $Person {
  String get name;
  int get age;
  $Address get address;
}
```

### Self-Referencing Trees

```dart
@Zorphy(generateJson: true)
abstract class $CategoryNode {
  String get id;
  String get name;
  List<$CategoryNode>? get children;
  $CategoryNode? get parent;
}
```

### Nested Patching

```dart
final patched = person.patchWithPerson(
  patchInput: PersonPatch.create()
    ..withAddressPatch(
      AddressPatch.create()..withCity('Los Angeles'),
    ),
);
```

### Generics

```dart
@Zorphy(generateJson: true)
abstract class $Result<T> {
  bool get success;
  T? get data;
  String? get errorMessage;
}
```

```dart
@Zorphy(generateJson: true)
abstract class $KeyValue<K, V> {
  K get key;
  V get value;
}
```

```dart
@Zorphy(generateJson: true)
abstract class $PaginatedResponse<T> {
  List<T> get items;
  int get currentPage;
  int get totalPages;
  int get totalItems;
  bool get hasNextPage;
}
```

### JSON Serialization

```dart
@Zorphy(generateJson: true)
abstract class $Product {
  String get id;
  String get name;
  double get price;
  DateTime get createdAt;
}
```

```dart
final json = product.toJson();
final lean = product.toJsonLean();
final restored = Product.fromJson(json);
```

### CopyWith

```dart
final updated = user.copyWith(name: 'Bob');
final changed = user.copyWith(name: 'Charlie', age: 31);
final withoutEmail = user.copyWith(email: null);
```

### Patching

```dart
final patch = UserPatch.create()
  ..withName('Alice Smith')
  ..withAge(31);

final patched = user.patchWithUser(patchInput: patch);
```

### Patch Algebra (v3 primitives)

`package:zorphy_annotation/zorphy_annotation.dart` also exports the v3 patch
algebra these generated patches will be rebuilt on. It is purely additive — the
`UserPatch.create()` surface above is untouched and is still what the generator
emits today.

`ZorphyPatch<T>` is the contract every patch implements: `isEmpty` /
`isNotEmpty`, `apply`, `compose`, `invert`, `toWire`. An EMPTY patch must be a
zero-copy no-op — `apply` returns the target itself, not a copy.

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

Laws the interface promises, and what to test against:

- empty-patch identity — `empty.apply(x)` is `identical` to `x`;
- composition order — `compose(next).apply(x) == next.apply(apply(x))`;
- `compose` is associative;
- `invert` round-trip — `p.invert(x).apply(p.apply(x)) == x`.

`PatchValue<V>` is one field's contribution: `PatchUnchanged` (leave the field
alone) or `PatchSet` (set it — `null` is a legal value, so `isSet` is what
distinguishes it from unchanged, not `valueOrNull == null`).

```dart
patch.name.fold(
  () => print('name untouched'),
  (value) => print('name set to $value'),
);
```

`PatchNested<Sub, SubPatch extends ZorphyPatch<Sub>>` wraps a nested patch so a
parent field can declare a precise nested patch type while still behaving like
a plain `ZorphyPatch<Sub>`: every member delegates, and `compose` unwraps a
`PatchNested` of the same `Sub` before delegating (the check is on `Sub`, not
on `SubPatch`), so a delegate narrowing `compose` to its own type never receives
the wrapper — for that `SubPatch`. A wrapper around a different patch type of
the same `Sub` is unwrapped too, and the delegate's narrowed parameter is what
rejects it.

`ListPatchOp<E>` / `MapPatchOp<K, V>` are sealed per-field edit operations —
switch over them exhaustively. `apply` always returns a FRESH collection and
never mutates its target. One caveat: `replaceAll` stores the collection you
hand it BY REFERENCE (a `const` op cannot copy it), so mutating that collection
afterwards changes what the op applies — pass a snapshot if you keep a handle
on the original.

```dart
const ListPatchOp<int> a = ListPatchOp.replaceAll([1, 2, 3]);
const ListPatchOp<int> b = ListPatchOp.append(4);
const ListPatchOp<int> c = ListPatchOp.removeAt(0);   // RangeError when out of range
const ListPatchOp<int> d = ListPatchOp.updateAt(0, 9); // RangeError when out of range

const MapPatchOp<String, int> m = MapPatchOp.replaceAll({'a': 1});
const MapPatchOp<String, int> p = MapPatchOp.put('a', 2);  // put IS the update
const MapPatchOp<String, int> r = MapPatchOp.remove('a');  // no-op when absent
```

Equality is exact-type across all of these: `PatchSet<int>(1)` and
`PatchSet<num>(1)` are never equal in either direction, and `MapReplaceAll`
hashes order-independently so it stays consistent with its order-independent
`==`.

### Multiple Inheritance

```dart
@Zorphy()
abstract class $Timestamped {
  DateTime get createdAt;
  DateTime? get updatedAt;
}

@Zorphy()
abstract class $Identified {
  String get id;
}

@Zorphy()
abstract class $Post implements $Timestamped, $Identified {
  String get title;
  String get content;
  String get authorId;
}
```

### Enums

```dart
enum UserStatus { active, inactive, suspended, pending }

@Zorphy(generateJson: true)
abstract class $Account {
  String get username;
  UserStatus get status;
  DateTime get createdAt;
}
```

### Advanced: ChangeTo and CompareTo

```dart
@Zorphy(generateJson: true, explicitSubTypes: [$Circle, $Rectangle])
abstract class $$Shape {
  String get name;
}
```

```dart
final rectangle = circle.changeToRectangle(width: 10.0, height: 15.0);
```

`changeTo` converts by round-tripping through JSON, so it is generated only when
the classes it dispatches over generate JSON: `generateJson: true` on every
declared subtype, and on the base too whenever the base is not sealed — a base
that is not sealed needs `nonSealed: true` as well, or it has no `toJson()` for
the switch's default case to call.

```dart
@Zorphy(generateCompareTo: true, generateJson: true)
abstract class $Document {
  String get title;
  String get content;
  int get version;
  List<String> get tags;
}
```

```dart
final diff = doc1.compareToDocument(doc2);
final updated = doc1.patchWithDocument(patchInput: DocumentPatch.create()..withContent(doc2.content));
```

## Best Practices

- Use $$ prefix for sealed abstract classes
- Use $ prefix for standard abstract classes
- Enable generateJson for serialization
- Use explicitSubTypes for polymorphic hierarchies
- Use nonSealed when subtypes may expand
- A `$$` base generates `sealed` only when the closed hierarchy is declared
  EXPLICITLY via `explicitSubTypes` on the base AND every declared subtype
  lives in the same file; without that declaration the base stays `abstract`
  (same-file subtypes alone do not seal — an unimported remote subtype would
  fail to compile), and subtypes declared in other files always generate
  `abstract`. `nonSealed: true` always opts out
- Prefer static factories for complex creation
- Use patching for partial updates

## File Structure

```
lib/src/domain/entities/
├── user/
│   ├── user.dart
│   ├── user.zorphy.dart
│   └── user.g.dart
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

## v3 polymorphic archetypes (3.0.0+)

The `@Zorphy(...)` surface above is the v2 API. v3 replaces every preset and
every `generate*` toggle with five zero-toggle archetypes: `@ZorphyEntity`,
`@ZorphyState`, `@ZorphyUnion`, `@ZorphyIntent` and `@ZorphyValue`. A class
carries exactly one, and polymorphism is declared by `implements $Parent`
rather than by `explicitSubTypes`.

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Notification {
  String get id;
  DateTime get createdAt;
}

@ZorphyEntity()
class $OrderNotification implements $Notification {
  String get orderId;
}
```

`PolymorphicClassEmitter` (ISSUE-003, #178) emits the class shape of one such
hierarchy from the resolved `PolymorphicIr`:

- a `sealed class` root and every `sealed class` intermediate, implementing the
  archetype marker base — `ZorphyEntityBase<Id>` (with `Id` taken from the
  principal-key field's real type) or `ZorphyValueBase`;
- a `final class` leaf that `extends` its NEAREST sealed ancestor, so it is a
  subtype of every level above it;
- the inherited `principalKey` getter, emitted ONCE on the root; subtypes reach
  it through `extends`, so do not redeclare it;
- `const <Leaf>.fromTrusted({required this.id, ...})` for a scalar-only
  payload; a collection field is snapshotted into an unmodifiable copy in the
  initializer list (`items = List<String>.unmodifiable(items)`), so the
  constructor drops `const` and a later mutation of the caller's collection
  cannot change an already-built instance;
- `copyWith`, where an omitted argument keeps the current value and an explicit
  `null` CLEARS a nullable field (through a library-level `_sentinel`).

Field data is passed alongside the IR (`Map<String, List<PolymorphicField>>`
keyed by the node's `$`-prefixed class name), because the IR itself carries
names, hierarchy links and the principal key but no fields.

`ZorphyEntityBase<Id>` and its siblings are MARKERS: they declare no members.
A generated `principalKey` getter is therefore the archetype's documented
contract, not an `@override`.

### Declared indexes: `@ZorphyIndex` (#996)

`@ZorphyIndex` is a repeatable CLASS annotation on an `@ZorphyEntity`. Its
positional argument is one field (`#price`) or an ordered component list
(`[#sellerId, #sku]`); `unique:` defaults to `false` and `name:` overrides the
default member name (the camel-joined component names).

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

The scaffold emits the annotations from `--index` (`--index sellerId,channel`,
repeatable; append `:unique`), auto-declaring any component the `--field` list
does not name. Generation then emits:

- `ListingIndexes` (`abstract final class`) with one `static const
  ZorphyIndex<Listing>` per index, in declaration order, plus `all`; each entry
  carries the ordered `ZorphyField` components and the `unique` flag.
- `Listing.descriptor.indexes`, returning `ListingIndexes.all` (an empty const
  list when the entity declares none).

`zorphy validate` reports an index component the entity does not declare as a
`ZORPHY_E007` error, and an `equals` query on a field no index covers as a
`ZORPHY_W001` warning carrying the `--> fix:` hint. `ZORPHY_E007` also covers an
empty index, a repeated component, and an index declared on a subtype (indexes
are root-only). An identity component counts as covered, and a composite index
covers only its leading component. Indexes are declarations,
not data: nothing on the wire changes. A `unique` index seeds its `int`, `num`
and `double` components linearly in the mock seed, so distinct seeds do not
collide on those; a `bool` or enum component keeps its natural cycle (and a
hint on a unique component is ignored), and a `String` component already
interpolates the seed.

### Composite principal keys (zorphy#997)

`principalKey` accepts an ORDERED list. The identity is then ONE typed value,
a record, not a map of loose components:

```dart
@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class $Listing {
  String get sellerId;
  String? get sku;
}
```

The generated surface is:

- `typedef ListingKey = ({String sellerId, String? sku});` in declaration
  order, and `Listing extends ZorphyEntityBase<ListingKey>` — a record has
  structural equality and a stable `hashCode`, so a key works in a `Set` or a
  `Map` unaided.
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

### `ZORPHY_LINT_NO_BOOL_FLAGS` and `@ZorphyDomainBool()` (3.0.0+)

The Chord no-boolean-flags rule flags behavioral mode switches and lifecycle
flags modelled as booleans on `@ZorphyState`, `@ZorphyIntent`, and polymorphic
subtypes:

- **Lifecycle flags** on `@ZorphyState` / `@ZorphyUnion` (`isLoading`, `isFetching`,
  `isCreating`, `isUpdating`, `isDeleting`, `hasError`, `isError`) must be modelled
  as `AsyncSlice<T>` variants or polymorphic subtypes.
- **Behavioral switches** on `@ZorphyIntent` or polymorphic variants (`isRetry`,
  `silent`, `noCache`, `force*`, `skip*`, `bypass*`) must be distinct polymorphic
  subtypes.
- **Escape hatch:** `@ZorphyDomainBool()` exempts genuine domain booleans, on
  either declaration form — an abstract getter (`@ZorphyDomainBool() bool get
  inStock;`) or a real field (`@ZorphyDomainBool() final bool inStock;`).
  Genuine domain booleans on `@ZorphyEntity` / `@ZorphyValue` (like `inStock`,
  `enabled`) are permitted by default.

**Where the rule reports.** `HierarchyResolver` runs the rule on the resolved
`PolymorphicIr` and appends each hit to `PolymorphicIr.diagnostics` (code
`ZORPHY_LINT_NO_BOOL_FLAGS`). The shared-part builder is the path
`build_runner` drives; it rejects any error diagnostic before writing output,
so a flagged hierarchy fails the real generation run.
`NoBoolFlagsLint.enforce(ir)` remains for callers that want the lint alone.

Union membership for the rule's scope includes a member that only
`implements` the union root, not just the factory variants.

## v3 trust-boundary wire codecs (3.0.0+)

A v3 hierarchy has exactly ONE wire entry point per direction — `fromWire` to
decode untrusted data, `toWire` to encode it. There is no `fromJson`/`toJson`
on the archetype surface, and no toggle to turn one on.

```dart
final result = Notification.fromWire(jsonDecode(body) as Map<String, Object?>);
switch (result) {
  case BoundaryOk(:final value):
    handle(value);                     // OrderNotification or PriceDropNotification
  case BoundaryErr(:final violations):
    log(violations.map((v) => '${v.path}: expected ${v.expected}, got ${v.actual}'));
}
```

`BoundaryCodecEmitter` (ISSUE-013, #188) emits those members from the resolved
`PolymorphicIr`:

- a **dispatch node** (the sealed root, or an abstract intermediate) resolves
  `raw[discriminatorKey]` — `kind` by default — against the tags of the
  concrete leaves BELOW it, and delegates to the matching leaf's `fromWire`.
  A missing or unknown tag is a `BoundaryErr` carrying one `FieldViolation` at
  `/<discriminatorKey>` whose `expected` names the tags that would have been
  accepted; it never throws.
- a **leaf** decodes each field through a total `is` test, collecting EVERY
  failure into one `BoundaryErr` before it returns, and passes the decoded
  values to `fromTrusted`. Its `toWire` re-injects the discriminator, so a
  round-trip dispatches back to the same leaf.
- **nested values** recurse: a `List<Contract>` or `Map<String, Contract>`
  field calls the element's own `fromWire` and re-paths its violations under
  the parent pointer, so a bad field inside the second element reports
  `/children[1]/contractId`.

### Schema policy and the recursion bound (#384)

Both directions take the same two optional named knobs, so a codec that
decodes untrusted input can encode under the identical policy:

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

A `DateTime` is an ISO-8601 string on the wire, `double` accepts an `int`
(a JSON `1` is a legal `1.0`), and an absent nullable field is a null value,
not a violation. Nothing is an `as`-cast, so arbitrary corrupt maps cannot
raise `TypeError` or `CastError` — the whole point of the boundary.

The emitted library must import
`package:zorphy_annotation/zorphy_annotation.dart` (where
`ZorphyBoundaryResult`/`BoundaryOk`/`BoundaryErr`/`FieldViolation` live), and
`BoundaryCodecEmitter.helperSpecs()` must be emitted ONCE per library — a
second copy is a duplicate-definition error.
