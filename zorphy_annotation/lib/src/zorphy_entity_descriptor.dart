import 'archetype_bases.dart';
import 'boundary.dart';
import 'patch.dart';
import 'query/field.dart';
import 'zorphy_field.dart';
import 'zorphy_wire_mode.dart';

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
/// [TValue] on the field accessors is `Object?`: a descriptor is heterogeneous
/// by construction (one entity carries fields of many types), so the principal
/// key and every field are widened to [Object] on read. The generated
/// `_<Entity>Descriptor` supplies the typed extractor closures.
abstract interface class ZorphyEntityDescriptor<T extends ZorphyEntityBase> {
  /// The generated entity's clean type name, e.g. `'Product'`.
  String get typeName;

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
  List<Field<T, Object?>> get principalKeyFields;

  /// Every field visible on [T], in declaration order (own fields first, then
  /// each ancestor's), each widened to [Object] on read.
  List<Field<T, Object?>> get fields;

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

  /// The wire form of [entity] — the generic seam over the generated
  /// `toWire`.
  Map<String, Object?> toWire(T entity);

  /// Decodes [raw] at the trust boundary — the generic seam over the generated
  /// static `fromWire`, which never leaks a raw [TypeError]/[CastError].
  ///
  /// [mode] is forwarded unchanged to that static decoder: the default
  /// [ZorphyWireMode.tolerant] ignores additive unknown keys (the transport
  /// policy), while a persistence adapter holding a stored row passes
  /// [ZorphyWireMode.strict] to reject contract drift. The entity's own
  /// `migrateWire` upcast runs inside the static decoder, before either
  /// policy is applied.
  ZorphyBoundaryResult<T> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  });

  /// The field addressed by [jsonPointer] (e.g. `'/name'` or `'name'`), or
  /// `null` when no visible field carries that name.
  Field<T, Object?>? fieldByPath(String jsonPointer);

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
  T extends ZorphyEntityBase,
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
abstract interface class ZorphySingleKeyDescriptor<T extends ZorphyEntityBase>
    implements ZorphyEntityDescriptor<T> {
  /// The field the entity's identity is read from — the `principalKey` the
  /// `@ZorphyEntity` annotation named (e.g. `#id`).
  Field<T, Object?> get principalKeyField;

  /// The principal-key value of [entity], read through [principalKeyField].
  Object principalKeyOf(T entity);
}

/// Source-compatibility shim for the scalar accessors 3.3.3 moved off the base
/// interface (issue #955).
///
/// [ZorphyEntityDescriptor] used to declare [principalKeyField] /
/// [principalKeyOf]; 3.3.3 moved them onto [ZorphySingleKeyDescriptor] as a
/// source-breaking change in a PATCH release, so every generic caller typed on
/// the base broke at compile time (a published kernel among them). The
/// extension restores those call sites without re-widening the base interface:
/// on a scalar descriptor it answers exactly as the old members did, and on a
/// composite one it throws a named [UnsupportedError] instead of silently
/// reading half an identity. New code should use [principalKeyFields],
/// [encodeKey] or [keyDigest].
///
/// Scheduled for removal in `3.8.0`: it is kept through `3.7.0` so a
/// repository migrating off `2.5.1` compiles at every step of a step-by-step
/// codemod. Do not add new uses of the deprecated members.
extension ZorphyScalarKeyAccess<T extends ZorphyEntityBase>
    on ZorphyEntityDescriptor<T> {
  /// The single identity field, for a scalar identity.
  ///
  /// Resolves on the STATIC type: it reads [principalKeyFields] of the
  /// descriptor as typed here, so a [ZorphySingleKeyDescriptor] reached through
  /// a [ZorphyEntityDescriptor] reference answers from [principalKeyFields],
  /// never from a `principalKeyField` override declared on the subtype.
  /// Generated descriptors answer identically either way because their
  /// [principalKeyFields] is the same field; the distinction only matters for
  /// a hand-written descriptor that overrides the two differently.
  ///
  /// Throws [UnsupportedError] when [principalKeyFields] is empty or
  /// composite.
  @Deprecated('Use principalKeyFields, encodeKey or keyDigest instead.')
  Field<T, Object?> get principalKeyField {
    final keyFields = principalKeyFields;
    if (keyFields.length != 1) {
      final components = keyFields.map((field) => field.name).join(', ');
      throw UnsupportedError(
        keyFields.isEmpty
            ? '$typeName declares no principal key; use principalKeyFields, '
                  'encodeKey or keyDigest instead of principalKeyField.'
            : '$typeName has a composite principal key ($components); use '
                  'principalKeyFields / encodeKey / keyDigest instead of '
                  'principalKeyField.',
      );
    }
    return keyFields.single;
  }

  /// The principal-key value of [entity], read through [principalKeyField].
  ///
  /// Throws [UnsupportedError] when the identity is empty or composite, when
  /// the identity field carries no value extractor, or when the extracted
  /// value is null (a null identity has no non-null [Object] to answer with).
  @Deprecated('Use encodeKey or keyDigest instead.')
  Object principalKeyOf(T entity) {
    final field = principalKeyField;
    final read = field.getValue;
    if (read == null) {
      throw UnsupportedError(
        '$typeName: principal key "${field.name}" has no value extractor; '
        'use encodeKey / keyDigest instead of principalKeyOf.',
      );
    }
    final value = read(entity);
    if (value == null) {
      throw UnsupportedError(
        '$typeName: principal key "${field.name}" is null; use validateKey / '
        'encodeKey instead of principalKeyOf.',
      );
    }
    return value;
  }
}
