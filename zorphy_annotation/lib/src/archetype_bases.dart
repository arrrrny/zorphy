/// Marker base interfaces for the v3.0.0 zero-toggle polymorphic archetypes.
///
/// These interfaces carry no behaviour — they exist so generated code and
/// consumer code can constrain a type parameter to "any subtype of a given
/// archetype family" at compile time (e.g. `T extends ZorphyEntityBase<Object>`).
///
/// They are the type-level half of the v3 polymorphism model; the annotation
/// classes that drive generation live in `archetypes.dart`.
library;

/// Base marker implemented by every polymorphic root/subtype in an
/// `@ZorphyEntity` hierarchy.
///
/// [Id] is the principal-key type: the type of the field named by
/// [ZorphyEntity.principalKey] on the root, inherited by every subtype.
abstract interface class ZorphyEntityBase<Id>
    implements ZorphyPolymorphicBase {}

/// Base marker implemented by every class in a `@ZorphyState` hierarchy.
abstract interface class ZorphyStateBase implements ZorphyPolymorphicBase {}

/// Base marker implemented by every member of a `@ZorphyUnion` hierarchy.
abstract interface class ZorphyUnionBase implements ZorphyPolymorphicBase {}

/// Base marker implemented by every class in a `@ZorphyIntent` hierarchy.
///
/// HARD RULE (#1041): this marker carries NO members. The digest is the opt-in
/// [ZorphyIntentDigestible] capability, and the base-typed call is the
/// [ZorphyIntentDigestCall] extension (issue #1059).
abstract interface class ZorphyIntentBase implements ZorphyPolymorphicBase {}

/// The intent digest capability: a generated intent's canonical digest.
///
/// Opt-in at the part, exactly like [ZorphyBoundedWireEncodable]: a generated
/// intent declares it (the emitter writes `intentDigest()` for every intent),
/// and a part generated before the capability existed does not. Keeping it off
/// [ZorphyIntentBase] is what stops a pre-floor part from becoming
/// abstract-by-missing-member on a fresh resolve. The 4.0.0 generated-part
/// floor is 3.8.1: a part generated before then does not declare this
/// capability, and the base-typed [ZorphyIntentDigestCall] throws a named
/// [UnsupportedError] for it rather than serving it.
abstract interface class ZorphyIntentDigestible {
  /// The canonical digest of this intent's meaning.
  ///
  /// Generated intents compute it over their own intent name and payload, so
  /// two intents carrying the same name and field values produce the same
  /// digest on every host and every run.
  String intentDigest();
}

/// The base-typed intent digest call, kept as an EXTENSION rather than a
/// member of [ZorphyIntentBase] (issue #1059).
///
/// The same break as the wire member: `3.7.0` declared `intentDigest()` on the
/// marker, so every intent part generated before it failed to compile. The
/// extension restores the call site without re-widening the interface: a part
/// that declares [ZorphyIntentDigestible] answers exactly as the member did,
/// and a pre-floor part throws a named [UnsupportedError] instead of failing
/// at compile time.
///
/// Post-major (issue #1669, the 4.0.0 generated-part floor of 3.8.1): the
/// 3.7.0 fallback this extension used to carry — reaching the instance method
/// of a 3.7.0 part that declared it on the marker without the capability
/// interface — is RETIRED. Dispatch is a static interface check now; a part
/// that does not declare [ZorphyIntentDigestible] is pre-floor and throws,
/// with no `dynamic` and no suppression.
extension ZorphyIntentDigestCall on ZorphyIntentBase {
  /// The canonical digest of this intent's meaning.
  ///
  /// Resolves on the STATIC type: through [ZorphyIntentBase] it dispatches at
  /// runtime to the value's own digest when the part declares
  /// [ZorphyIntentDigestible]; on a concrete class that declares one, the
  /// instance member wins as usual. A pre-floor part (generated before
  /// zorphy 3.8.1, which did not declare the capability) throws a named
  /// [UnsupportedError] instead of a dynamic member lookup.
  String intentDigest() {
    // `this` is not promotable inside an extension, so the interface member is
    // invoked through an explicit cast to the capability interface — a
    // promoted/aliased call would bind back to this extension (recursion).
    if (this is ZorphyIntentDigestible) {
      return (this as ZorphyIntentDigestible).intentDigest();
    }
    throw UnsupportedError(
      '$runtimeType was generated before zorphy 3.8.1, the supported '
      'generated-part floor, and has no intent digest capability; regenerate '
      'its .zorphy.dart part.',
    );
  }
}

/// Base marker implemented by every class in a `@ZorphyValue` hierarchy.
abstract interface class ZorphyValueBase implements ZorphyPolymorphicBase {}

/// The shared wire capability: a value that can render itself as a
/// JSON-compatible map keyed by wire field name.
///
/// It is the common type of the archetype families and the patch algebra
/// ([ZorphyPatch] implements it too), so a consumer can encode either through
/// one interface instead of a `dynamic` cast.
abstract interface class ZorphyWireEncodable {
  /// The wire form of this value: its fields keyed by their wire names.
  Map<String, Object?> toWire();
}

/// The recursion bound [ZorphyBoundedWireEncodable.toWire] applies when its
/// caller names no `maxDepth` — the one number every generated archetype's
/// encoder bounds itself with.
///
/// It is a named constant rather than a literal in the declaration because the
/// bound is a PUBLIC contract, not an implementation detail: a consumer that
/// calls `toWire()` on a base-typed value needs to know how deep the encode may
/// go before it fails, and a consumer that wants a different bound has to pass
/// one. The declaration's default and any implementation that mirrors it name
/// this constant, so the number has exactly one home and an edit to it is a
/// deliberate contract change with a test behind it.
const int zorphyWireMaxDepth = 64;

/// Common super-marker shared by all five archetype families.
///
/// A type parameter bounded by `ZorphyPolymorphicBase` accepts a subtype from
/// any archetype family, which is what generic patch/lens/codec helpers bound
/// themselves to.
///
/// HARD RULE (#1041): this interface carries NO members. A member added here
/// (or to any family marker below) is inherited by every class that
/// `implements` it, so every `.zorphy.dart` part generated before the addition
/// becomes abstract-by-missing-member and stops compiling on a fresh resolve.
/// That is a breaking change whatever the version number says. The wire
/// capability is [ZorphyBoundedWireEncodable] (declared by generated parts)
/// plus the [ZorphyPolymorphicWire] extension (callable through this type), not
/// a member of this marker.
abstract interface class ZorphyPolymorphicBase {}

/// The wire capability of a generated archetype, with the recursion policy
/// carried explicitly.
///
/// A generated archetype implements it alongside its family marker; a part
/// generated before 3.8.1 — the 4.0.0 generated-part floor — does not, which
/// is exactly why the marker above cannot declare the member: the interface is
/// OPT-IN at the part, not a requirement of the family. A pre-floor part gets
/// a named [UnsupportedError] from the base-typed [ZorphyPolymorphicWire]
/// call instead of being served by a dynamic lookup.
///
/// The no-argument call is part of [ZorphyWireEncodable]; [depth] and
/// [maxDepth] carry the recursion policy across a generic hop: a value
/// reached through an unbounded type parameter restarts its own encode, so
/// the hop must forward the parent's count and bound or the depth guard never
/// sees the enclosing chain (a cyclic generic graph would then recurse
/// without a bound). An implementation that does not bound its recursion may
/// ignore them.
///
/// The bound itself is [zorphyWireMaxDepth], so a caller that omits
/// `maxDepth` and an implementation that mirrors the default bound the same
/// number.
abstract interface class ZorphyBoundedWireEncodable
    implements ZorphyWireEncodable {
  @override
  Map<String, Object?> toWire({
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
  });
}

/// The base-typed wire call, kept as an EXTENSION rather than a member of
/// [ZorphyPolymorphicBase] (issue #1041).
///
/// `3.7.0` declared `toWire()` on the archetype bases; every part generated
/// before it then failed to compile ("missing implementations for these
/// members: ZorphyPolymorphicBase.toWire, ZorphyWireEncodable.toWire"). The
/// extension restores the call site without re-widening the interface: a part
/// that declares [ZorphyBoundedWireEncodable] (or [ZorphyWireEncodable])
/// answers exactly as the member did, and a pre-floor part throws a named
/// [UnsupportedError] instead of failing at compile time.
///
/// Post-major (issue #1669, the 4.0.0 generated-part floor of 3.8.1): the
/// 3.7.0 fallback this extension used to carry — reaching the instance method
/// of a 3.7.0 part that declared it on the marker without either capability
/// interface — is RETIRED. Dispatch is a static interface check now; a part
/// that declares neither capability is pre-floor and throws, with no
/// `dynamic` and no suppression. Each interface member is invoked through an
/// explicit cast to the capability interface, so the call binds to the
/// interface member and never back to this extension (no recursion).
extension ZorphyPolymorphicWire on ZorphyPolymorphicBase {
  /// The wire form of this value: its fields keyed by their wire names.
  ///
  /// Resolves on the STATIC type: through [ZorphyPolymorphicBase] it dispatches
  /// at runtime to the value's own encoder when the part declares
  /// [ZorphyBoundedWireEncodable] (bounded, forwarding depth/maxDepth) or
  /// [ZorphyWireEncodable] (unbounded); a pre-floor part (generated before
  /// zorphy 3.8.1, declaring neither capability) throws a named
  /// [UnsupportedError].
  Map<String, Object?> toWire({
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
  }) {
    // `this` is not promotable inside an extension, so each interface member is
    // invoked through an explicit cast to the capability — a promoted/aliased
    // call would bind back to this extension (recursion).
    if (this is ZorphyBoundedWireEncodable) {
      return (this as ZorphyBoundedWireEncodable).toWire(
        depth: depth,
        maxDepth: maxDepth,
      );
    }
    if (this is ZorphyWireEncodable) {
      return (this as ZorphyWireEncodable).toWire();
    }
    throw UnsupportedError(
      '$runtimeType was generated before zorphy 3.8.1, the supported '
      'generated-part floor, and does not declare the wire encoding '
      'capability; regenerate its .zorphy.dart part.',
    );
  }
}
