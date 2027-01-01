// The key descriptors, patch-wire decodable and value descriptor of zorphy_entity_descriptor.dart.
///
//
// Part of zorphy_entity_descriptor.dart; see the facade for the core entity/type descriptors.
part of '../zorphy_entity_descriptor.dart';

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
  ZorphyDescriptorField<T, Object?> get principalKeyField;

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
/// eligible node of a value OR union hierarchy, so a registry that accepts
/// [ZorphyTypeDescriptor] keeps the type instead of silently dropping it
/// (`ZfaTypeRegistry` in `zuraffa_core` accepted only
/// [ZorphyEntityDescriptor], which is how the Vendure input object vanished
/// from its module's static list, and how a `@ZorphyUnion` root such as
/// `AppFailure` exposed no `descriptor.typeName` for its consumers to key on
/// — arrrrny/zorphy#1700).
///
/// "Eligible" is narrower than "every node": a generic node, a node below a
/// generic ancestor, or a node with a generic descendant is omitted (its type
/// parameters cannot be supplied to `fromWire` nor written through by the
/// rebuild switch, and a static member cannot reference the class's own type
/// parameters). A union root and its variants are NOT omitted for being
/// unions — they lower to the value archetype and are identity-free like any
/// other value (arrrrny/zorphy#1700). The constant is named `descriptor` when
/// that member is free, else `valueDescriptor`, else `$$descriptor`; a node
/// whose own or inherited members occupy all three gets no constant (and no
/// descriptor class) at all.
abstract interface class ZorphyValueDescriptor<T extends ZorphyPolymorphicBase>
    implements ZorphyTypeDescriptor<T> {}
