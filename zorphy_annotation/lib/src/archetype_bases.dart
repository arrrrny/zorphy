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
abstract interface class ZorphyIntentBase implements ZorphyPolymorphicBase {
  /// The canonical digest of this intent's meaning.
  ///
  /// Generated intents compute it over their own intent name and payload, so
  /// two intents carrying the same name and field values produce the same
  /// digest on every host and every run. Declared here so a replay receiver
  /// can verify an intent through the base type instead of a `dynamic` call.
  String intentDigest();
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

/// Common super-marker shared by all five archetype families.
///
/// A type parameter bounded by `ZorphyPolymorphicBase` accepts a subtype from
/// any archetype family, which is what generic patch/lens/codec helpers bound
/// themselves to.
abstract interface class ZorphyPolymorphicBase implements ZorphyWireEncodable {
  /// The wire form of this value: its fields keyed by their wire names.
  ///
  /// Every generated archetype implements it (entities and values through
  /// their boundary codec, intents through their own payload, patches through
  /// their patch map), so a consumer holding only the base type can encode a
  /// value without a `dynamic` cast. A generic archetype's implementation may
  /// take optional codec parameters for its type arguments; they are all
  /// optional, so the no-argument call still typechecks.
  ///
  /// [depth] and [maxDepth] carry the recursion policy across a generic hop:
  /// a value reached through an unbounded type parameter restarts its own
  /// encode, so the hop must forward the parent's count and bound or the
  /// depth guard never sees the enclosing chain (a cyclic generic graph would
  /// then recurse without a bound). An implementation that does not bound its
  /// recursion may ignore them.
  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});
}
