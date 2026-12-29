import 'archetype_bases.dart';
import 'boundary.dart';
import 'patch.dart';
import 'query/field.dart';
import 'zorphy_field.dart';
import 'zorphy_wire_mode.dart';

/// The common wire-descriptor contract: every descriptor family — value,
/// entity, intent, state and union — decodes its wire form through this one
/// seam, so a registry or a generic algorithm can hold a descriptor of any
/// archetype without naming its family interface (zorphy#1462).
///
/// Only the decode seam is shared here: the name accessor differs per family
/// ([ZorphyTypeDescriptor.typeName] vs [ZorphyIntentDescriptor.intentName]) and
/// the identity/patch surface is family-specific, so the contract deliberately
/// stops at the trust-boundary decode every family must answer.
abstract interface class ZorphyWireDescriptor<T> {
  /// Decodes [raw] at the trust boundary, never leaking a raw
  /// [TypeError]/[CastError].
  ///
  /// This is the single decode seam the descriptor families unify on: the
  /// entity/value interface carries an optional wire mode, the intent seam
  /// does not, and both satisfy this member — a consumer holding a
  /// [ZorphyWireDescriptor] decodes regardless of which family produced it.
  ZorphyBoundaryResult<T> fromWire(Map<String, Object?> raw);
}

/// The archetype-agnostic descriptor surface: one reflection-free seam over a
/// generated type's name, fields and wire codec.
///
/// [ZorphyEntityDescriptor] narrows this to an identity-bearing aggregate and
/// [ZorphyValueDescriptor] to an identity-free value object, so a consumer that
/// only needs to read fields or round-trip wire data can accept either through
/// this base instead of naming one family (arrrrny/zorphy#1167). The generated
/// `_<Name>Descriptor` classes implement the family interface, and every family
/// interface is a [ZorphyTypeDescriptor], so one registry can hold both.
///
/// [T] is bounded by [ZorphyPolymorphicBase] rather than one archetype family's
/// marker: the descriptor describes whatever generated archetype it belongs to.
///
/// /// **Deprecated for v4 (issue #1462):** the [fields] / [fieldByPath]
/// /// members bind the legacy v2 `Field`. They are retained so existing
/// /// descriptors keep compiling; the v4 migration moves the descriptor surface
/// /// to `ZorphyField`, which carries the full wire metadata and accessors.
abstract interface class ZorphyTypeDescriptor<T extends ZorphyPolymorphicBase>
    implements ZorphyWireDescriptor<T> {
  /// The generated type's clean name, e.g. `'Product'`.
  String get typeName;

  /// Every field visible on [T], in declaration order (own fields first, then
  /// each ancestor's), each widened to [Object] on read.
  List<Field<T, Object?>> get fields;

  /// The wire form of [entity] — the generic seam over the generated
  /// `toWire`.
  Map<String, Object?> toWire(T entity);

  /// Decodes [raw] at the trust boundary — the generic seam over the generated
  /// static `fromWire`, which never leaks a raw [TypeError]/[CastError].
  ///
  /// [mode] is forwarded unchanged to that static decoder: the default
  /// [ZorphyWireMode.tolerant] ignores additive unknown keys (the transport
  /// policy), while a persistence adapter holding a stored row passes
  /// [ZorphyWireMode.strict] to reject contract drift.
  ///
  /// On a `@ZorphyEntity` that static decoder runs the entity's own
  /// `migrateWire` upcast from the stored schema version FIRST and applies
  /// [mode] to the upcast map after it — an adapter reading a persisted row
  /// relies on that ordering, so it holds the raw row and lets this method
  /// forward it.
  @override
  ZorphyBoundaryResult<T> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  });

  /// The field addressed by [jsonPointer] (e.g. `'/name'` or `'name'`), or
  /// `null` when no visible field carries that name.
  Field<T, Object?>? fieldByPath(String jsonPointer);
}

/// A reflection-free, generic runtime seam over a generated `@ZorphyState`.
///
/// Strategy for `@ZorphyState` (issue #1462): a state is identity-free and
/// lifecycle-bearing — it has fields and a wire codec like a value, but no
/// principal key and no patch algebra, and its transitions are declared on the
/// annotation rather than derived. The descriptor therefore mirrors
/// [ZorphyValueDescriptor] for the field/wire surface and implements the
/// common [ZorphyWireDescriptor] decode seam, and the generator emits one
/// `static const <State>descriptor` per state following the same const-shape
/// rule as the entity and intent descriptors. Until the generator emits it,
/// this interface is the contract a state descriptor is written against.
abstract interface class ZorphyStateDescriptor<T extends ZorphyStateBase>
    implements ZorphyWireDescriptor<T> {}

/// A reflection-free, generic runtime seam over a generated `@ZorphyUnion`.
///
/// Strategy for `@ZorphyUnion` (issue #1462): a union is polymorphic — it
/// carries a discriminator and explicit subtypes, so its descriptor dispatches
/// on that tag the way [ZorphyIntentDescriptor] does for an intent hierarchy,
/// and it implements the common [ZorphyWireDescriptor] decode seam. The
/// generator emits one `static const <Union>descriptor` per union with the
/// same const-shape rule; until then this interface is the contract such a
/// descriptor is written against.
abstract interface class ZorphyUnionDescriptor<T extends ZorphyUnionBase>
    implements ZorphyWireDescriptor<T> {}

/// A reflection-free, generic runtime seam over a generated `@ZorphyEntity`.
///
/// Dart AOT has no `dart:mirrors`, so a generic container (`ZfaStore`,
/// `ZfaDocument<T>`) cannot discover an entity's principal key, fields, diff,
/// patch or wire codec from the type alone. The code generator emits one
/// `static const <Entity>descriptor = _<Entity>Descriptor();` on every
/// `@ZorphyEntity`, and a generic algorithm operates purely on
/// [ZorphyEntityDescriptor<T>] — no `runtimeType` switch, no reflective field
/// lookup, valid under AOT (issue #251 / ZRP-003).
///
/// The descriptor is the first generic seam over two surfaces that are static
/// on generated types: `fromWire` (a static on the entity, returning a
/// [ZorphyBoundaryResult]) and `diff` (a static on `<Entity>Patch`). The
/// emitted `_<Entity>Descriptor` closes over both, so a caller holding only the
/// descriptor can round-trip an entity it never names concretely.
///
/// The identity-free half (name, fields, wire codec) is inherited from
/// [ZorphyTypeDescriptor], the surface a `@ZorphyValue` descriptor shares.
///
/// [TValue] on the field accessors is `Object?`: a descriptor is heterogeneous
/// by construction (one entity carries fields of many types), so the principal
/// key and every field are widened to [Object] on read. The generated
/// `_<Entity>Descriptor` supplies the typed extractor closures.
abstract interface class ZorphyEntityDescriptor<
  T extends ZorphyEntityBase<Object?>
>
    implements ZorphyTypeDescriptor<T> {
  /// The current schema version of the entity's wire envelope.
  int get schemaVersion;

  /// Optional upcaster chain that upgrades a persisted wire map from
  /// `fromVersion` to [schemaVersion] prior to decoding.
  Map<String, Object?> Function(Map<String, Object?> _, int _)? get migrateWire;

  /// The fields the entity's identity is read from, in DECLARATION order.
  ///
  /// One entry for a scalar identity (`principalKey: #id`), several for a
  /// composite one (`principalKey: [#sellerId, #sku]`). The order is the order
  /// the annotation declared, because it is the order [encodeKey], [keyDigest]
  /// and [validateKey] walk — an unordered identity could not round-trip a
  /// digest (issue #843).
  /// The fields the entity's identity is read from, in DECLARATION order.
  ///
  /// /// **Deprecated for v4 (issue #1462):** binds the legacy v2 `Field`; the
  /// /// v4 migration returns `ZorphyField`.
  List<Field<T, Object?>> get principalKeyFields;

  /// The indexes DECLARED over [T], in declaration order (issue #996).
  ///
  /// Each entry is a [ZorphyIndex] naming its ordered component fields and
  /// whether the tuple is unique. The generated `<Entity>Indexes` class owns
  /// the constants; a descriptor with no declared index answers an empty list.
  List<ZorphyIndex<T>> get indexes;

  /// The patch that turns `previous` into `next` — the generic name for the
  /// generated `<Entity>Patch.diff`.
  ZorphyPatch<T> diff(T _, T _);

  /// Returns `entity` with `patch` applied — the generic seam over the
  /// generated patch's `apply`.
  T applyPatch(T _, ZorphyPatch<T> _);

  /// The exact set of JSON pointers BOTH `a` and `b` change — the conflict set
  /// a three-way sync surfaces.
  ///
  /// The changed top-level fields are the patches' wire keys, so the conflict
  /// set is the intersection rendered as JSON pointers — reflection-free and
  /// identical for every entity.
  Set<String> conflictingPaths(ZorphyPatch<T> _, ZorphyPatch<T> _);

  /// Applies `next` over `base` — the three-way-merge name for composition,
  /// delegating to [ZorphyPatch.compose] whose left-to-right law
  /// `apply(x) == next.apply(apply(x))` every generated patch satisfies.
  ZorphyPatch<T> composePatches(ZorphyPatch<T> _, ZorphyPatch<T> _);

  /// The ordered identity of [entity] as field name → value.
  ///
  /// Composite-safe by construction: the map carries one entry per
  /// [principalKeyFields] component, in declaration order, so it IS the
  /// identity — never a synthesized `'$seller|$sku'` string. The generated
  /// implementation reads each component through its own getter, and the
  /// result is what a composite patch envelope or outbox entry carries.
  Map<String, Object?> encodeKey(T entity);

  /// Every [principalKeyFields] component of [entity], enforced non-null.
  ///
  /// Returns `BoundaryOk(null)` when the whole identity is present and a
  /// [BoundaryErr] carrying one [FieldViolation] per missing component
  /// (`path: '/sellerId'`, `code: 'missing_principal_key'`) otherwise — the
  /// boundary result a store checks before bucketing by [keyDigest]. A
  /// non-nullable component can never violate, so a scalar identity always
  /// validates; a composite one may declare an optional component, which is
  /// exactly what this guard is for.
  ZorphyBoundaryResult<void> validateKey(T entity);

  /// A canonical, transport-safe digest of [entity]'s ordered identity.
  ///
  /// Length-prefixed and order-bound — `"8:sellerId^@=1:1|3:sku^@=2:23|"`
  /// (each segment is `name^@tag value`, with `=` for a non-null value and
  /// `~` for a null one, so a null component never collides with the text
  /// `'~null'`) — so it is:
  ///
  /// * **stable across isolates and runs**: it is built from the component
  ///   names and values only, never from [Object.hashCode] (which is seeded per
  ///   process and would make a persisted bucket key unreproducible), and
  /// * **collision-free where it must be**: two entities whose components are
  ///   swapped never share a digest, while equal components in different object
  ///   instances always do.
  String keyDigest(T entity);

  /// The value of the single identity component named [field], or `null` when
  /// [field] is not a principal-key component.
  Object? keyComponent(T entity, String field);

  /// Decodes an encoded identity ([encodeKey]'s map) back into the entity's
  /// typed key.
  ///
  /// The inverse of [encodeKey]: a SCALAR identity answers its field's value
  /// type, a COMPOSITE one answers the entity's generated key type (a record,
  /// zorphy#997). A component that is missing or ill-typed is a [BoundaryErr]
  /// naming its JSON pointer (`/sellerId`) instead of a cast error, so a
  /// store can reject a partial key at the boundary.
  ///
  /// The base interface can only name `Object?`; a generated composite
  /// descriptor narrows the return covariantly through
  /// [ZorphyCompositeKeyDescriptor], so `Listing.descriptor.decodeKey(...)` is
  /// statically `ZorphyBoundaryResult<ListingKey>`.
  ZorphyBoundaryResult<Object?> decodeKey(Map<String, Object?> key);
}

/// A descriptor whose identity is a COMPOSITE key of type [K] (zorphy#997).
///
/// [K] is the entity's generated key type (`typedef ListingKey =
/// ({String sellerId, String? sku});`), a record in the annotation's declared
/// component order. A record brings structural equality, a stable `hashCode`
/// and `const` construction for free, so a key works in a `Set` or a `Map`
/// unaided while [ZorphyEntityDescriptor.keyDigest] stays the wire-stable
/// digest.
///
/// The descriptor narrows [decodeKey] to [K]: a caller holding the generated
/// descriptor decodes a wire key straight into the typed identity, and a
/// partial map is a [BoundaryErr] naming the missing component.
abstract interface class ZorphyCompositeKeyDescriptor<
  T extends ZorphyEntityBase<Object?>,
  K extends Object?
>
    implements ZorphyEntityDescriptor<T> {
  /// Decodes [key] into the typed identity [K].
  ///
  /// `decodeKey(encodeKey(entity))` round-trips for a complete,
  /// well-typed entity.
  @override
  ZorphyBoundaryResult<K> decodeKey(Map<String, Object?> key);
}

/// A descriptor whose identity is a SINGLE field — the `principalKey: #id`
/// form, and every entity generated before composite keys existed.
///
/// Kept as its own interface so the scalar accessors stay exactly as they were
/// for a scalar entity, and are simply ABSENT for a composite one: a caller
/// that assumes one key gets a compile error instead of a runtime surprise
/// (issue #843). Generic code that accepts either form takes
/// [ZorphyEntityDescriptor] and uses [encodeKey] / [keyDigest].
abstract interface class ZorphySingleKeyDescriptor<
  T extends ZorphyEntityBase<Object?>
>
    implements ZorphyEntityDescriptor<T> {
  /// The field the entity's identity is read from — the `principalKey` the
  /// `@ZorphyEntity` annotation named (e.g. `#id`).
  ///
  /// Deprecated for v4 (issue #1462): binds the legacy v2 `Field`; the v4
  /// migration returns a `ZorphyField`.
  Field<T, Object?> get principalKeyField;

  /// The principal-key value of [entity], read through [principalKeyField].
  Object principalKeyOf(T entity);
}

/// Opt-in capability: decode a patch envelope through the descriptor
/// (issue #1274).
///
/// A generated descriptor declares this in its `implements` clause so a
/// generic runtime (`IsolateZfaLink<T>`, a `HydrateBatch` worker isolate, a
/// sync outbox) holding only [ZorphyEntityDescriptor] can decode a
/// `ZorphyPatch<T>` it never names concretely. The members live OFF the family
/// interfaces — the exact [ZorphyBoundedWireEncodable] shape (issue #1041) —
/// so a part generated before the capability still compiles: the base-typed
/// call site resolves through the [ZorphyDescriptorPatchWire] extension, and
/// an older part throws a named [UnsupportedError] instead of failing to
/// compile.
abstract interface class ZorphyPatchWireDecodable<
  T extends ZorphyEntityBase<Object?>
>
    implements ZorphyEntityDescriptor<T> {
  /// Decodes a patch envelope at the trust boundary — the generic seam over
  /// the generated `<Entity>Patch.fromWire` static.
  ///
  /// No wire mode: the concrete patch decoder owns the envelope's unknown-key
  /// policy (a hierarchy root rejects ops it cannot express; a bare patch map
  /// reads only the fields it knows), and this seam is held to "decodes
  /// exactly what `<Entity>Patch.fromWire(raw)` decodes" rather than
  /// advertising a policy the delegate does not implement.
  ZorphyBoundaryResult<ZorphyPatch<T>> patchFromWire(Map<String, Object?> raw);
}

/// Opt-in capability: digest an encoded identity map (issue #1274).
///
/// The seam a caller needs when it holds a key it decoded from wire — a
/// persisted row, an outbox entry — and must bucket it by
/// [ZorphyEntityDescriptor.keyDigest] without allocating a dummy entity just
/// to reach the digest.
abstract interface class ZorphyKeyMapDigestible<
  T extends ZorphyEntityBase<Object?>
>
    implements ZorphyEntityDescriptor<T> {
  /// A canonical, transport-safe digest of the encoded identity [key]
  /// ([ZorphyEntityDescriptor.encodeKey]'s map).
  ///
  /// Validates every component through [ZorphyEntityDescriptor.decodeKey] and
  /// formats with the exact [ZorphyEntityDescriptor.keyDigest] encoding, so
  /// `keyDigestFromMap(encodeKey(entity)) == keyDigest(entity)`
  /// byte-for-byte. A key with a missing or ill-typed component is a
  /// [BoundaryErr] carrying [decodeKey]'s own violations.
  ZorphyBoundaryResult<String> keyDigestFromMap(Map<String, Object?> key);
}

/// Opt-in capability: digest a TYPED SINGLE identity value (issue #1274).
abstract interface class ZorphySingleKeyDigestible<
  T extends ZorphyEntityBase<Object?>
>
    implements ZorphySingleKeyDescriptor<T> {
  /// A canonical digest of the scalar identity [key] — the
  /// [ZorphyEntityDescriptor.keyDigest] encoding over the key value itself, no
  /// entity required.
  String keyDigestOf(Object key);
}

/// Opt-in capability: digest a TYPED COMPOSITE identity record (issue #1274).
abstract interface class ZorphyCompositeKeyDigestible<
  T extends ZorphyEntityBase<Object?>,
  K extends Object?
>
    implements ZorphyCompositeKeyDescriptor<T, K> {
  /// A canonical digest of the composite identity [key] — the
  /// [ZorphyEntityDescriptor.keyDigest] encoding with the components in
  /// declaration order, no entity required.
  String keyDigestOf(K key);
}

/// The base-typed patch-wire call, kept as EXTENSIONS rather than members of
/// the descriptor interfaces (issue #1041's shape).
///
/// A generated descriptor that declares [ZorphyPatchWireDecodable] or
/// [ZorphyKeyMapDigestible] answers exactly as the member did; an older
/// generated part throws a named [UnsupportedError] instead of failing at
/// compile time. The dispatch widens `this` to [Object] first: inside an
/// extension, a promoted call on an alias of `this` keeps the receiver's
/// static type and can bind back to THIS extension instead of the instance
/// member (infinite recursion).
extension ZorphyDescriptorPatchWire<T extends ZorphyEntityBase<Object?>>
    on ZorphyEntityDescriptor<T> {
  /// See [ZorphyPatchWireDecodable.patchFromWire].
  ZorphyBoundaryResult<ZorphyPatch<T>> patchFromWire(Map<String, Object?> raw) {
    final Object self = this;
    if (self is ZorphyPatchWireDecodable<T>) {
      return self.patchFromWire(raw);
    }
    throw UnsupportedError(
      '${self.runtimeType} was generated before zorphy emitted '
      'patchFromWire on descriptors; regenerate its .zorphy.dart part.',
    );
  }

  /// See [ZorphyKeyMapDigestible.keyDigestFromMap].
  ZorphyBoundaryResult<String> keyDigestFromMap(Map<String, Object?> key) {
    final Object self = this;
    if (self is ZorphyKeyMapDigestible<T>) {
      return self.keyDigestFromMap(key);
    }
    throw UnsupportedError(
      '${self.runtimeType} was generated before zorphy emitted '
      'keyDigestFromMap on descriptors; regenerate its .zorphy.dart part.',
    );
  }
}

/// The base-typed digest call for the single-key family — see
/// [ZorphyDescriptorPatchWire] for why this is an extension.
extension ZorphySingleKeyDescriptorDigest<T extends ZorphyEntityBase<Object?>>
    on ZorphySingleKeyDescriptor<T> {
  /// See [ZorphySingleKeyDigestible.keyDigestOf].
  String keyDigestOf(Object key) {
    final Object self = this;
    if (self is ZorphySingleKeyDigestible<T>) {
      return self.keyDigestOf(key);
    }
    throw UnsupportedError(
      '${self.runtimeType} was generated before zorphy emitted '
      'keyDigestOf on descriptors; regenerate its .zorphy.dart part.',
    );
  }
}

/// The base-typed digest call for the composite-key family — see
/// [ZorphyDescriptorPatchWire] for why this is an extension.
extension ZorphyCompositeKeyDescriptorDigest<
  T extends ZorphyEntityBase<Object?>,
  K extends Object?
>
    on ZorphyCompositeKeyDescriptor<T, K> {
  /// See [ZorphyCompositeKeyDigestible.keyDigestOf].
  String keyDigestOf(K key) {
    final Object self = this;
    if (self is ZorphyCompositeKeyDigestible<T, K>) {
      return self.keyDigestOf(key);
    }
    throw UnsupportedError(
      '${self.runtimeType} was generated before zorphy emitted '
      'keyDigestOf on descriptors; regenerate its .zorphy.dart part.',
    );
  }
}

/// A reflection-free, generic runtime seam over a generated `@ZorphyValue`.
///
/// The sibling of [ZorphyEntityDescriptor] for the identity-free value family
/// (arrrrny/zorphy#1167). A value object has no principal key and no patch, so
/// the entity descriptor's identity surface cannot describe one; what a
/// descriptor-driven registry needs from it is exactly the shared
/// [ZorphyTypeDescriptor] half — its stable [typeName], its [fields] and its
/// wire codec ([toWire] / [fromWire]).
///
/// The generator emits one
/// `static const <Value>descriptor = _<Value>Descriptor._();` on every
/// eligible `@ZorphyValue` node, so a registry that accepts
/// [ZorphyTypeDescriptor] keeps the type instead of silently dropping it
/// (`ZfaTypeRegistry` in `zuraffa_core` accepted only
/// [ZorphyEntityDescriptor], which is how the Vendure input object vanished
/// from its module's static list).
///
/// "Eligible" is narrower than "every value": a `@ZorphyUnion` root belongs to
/// the union family, and a generic node, a node below a generic ancestor, or a
/// node with a generic descendant is omitted (its type parameters cannot be
/// supplied to `fromWire` nor written through by the rebuild switch). The
/// constant is named `descriptor` when that member is free, else
/// `valueDescriptor`, else `$$descriptor`; a node whose own or inherited
/// members occupy all three gets no constant (and no descriptor class) at all.
abstract interface class ZorphyValueDescriptor<T extends ZorphyValueBase>
    implements ZorphyTypeDescriptor<T> {}
