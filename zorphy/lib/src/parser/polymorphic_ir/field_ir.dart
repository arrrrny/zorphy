part of '../polymorphic_ir.dart';

final class ZorphyFieldIr {
  /// The field name, without any `get`/`set` keyword.
  final String name;

  /// The declared type, as source text (`String`, `List<int>`, ...).
  final String type;

  /// Whether the declared type is nullable (`String?`).
  ///
  /// This stays faithful to the SOURCE `?`: emitters use it for API shape
  /// (`fromTrusted` requiredness, `copyWith`'s clear-to-null sentinel), where a
  /// nullable-bounded type parameter must still behave as nullable — an
  /// unbounded `I` can be instantiated as `String?`. The redundant `?` in the
  /// emitted TYPE TEXT is suppressed separately by [suppressQuestionMark].
  final bool isNullable;

  /// Whether a hand-built IR explicitly marks the source `?` as redundant.
  ///
  /// Resolved source keeps the author's `?`: suppressing it on an unbounded
  /// type parameter makes the generated constructor reject nullable values
  /// (#351). The flag remains for callers that construct IR directly.
  final bool suppressQuestionMark;

  /// Whether the declaration carries `@ZorphyDomainBool()` — the author's
  /// explicit claim that this boolean is part of the domain rather than a
  /// behavioral mode switch (ISSUE-005, #180).
  ///
  /// `ZORPHY_LINT_NO_BOOL_FLAGS` skips an exempted field; nothing else reads
  /// the flag, so the escape hatch changes no emitted code.
  final bool isDomainBool;

  /// The declared WIRE key for this field (`@ZorphyField(wireName: 'id')` or a
  /// recognized `@JsonKey(name: 'id')`), or `null` when the wire key is the
  /// Dart field name (zorphy#1025).
  final String? wireName;

  /// Whether the declaration carries `@ZorphyField(ignore: true)`: the field
  /// stays a constructor/patch member but is excluded from `toWire`/`fromWire`
  /// (zorphy#1025).
  final bool isIgnored;

  /// The declared `@ZorphyField(includeIfNull: …)` override, or `null` when
  /// the emitter keeps its default null-key policy (issue #1275).
  final bool? includeIfNull;

  /// The declared `@ZorphyField(unknownEnumValue: …)` fallback, as the source
  /// enum constant expression (`MyEnum.unknown`), or `null` (issue #1275).
  final String? unknownEnumValue;

  /// Whether the field participates in an intent's `intentDigest()`
  /// (`@ZorphyField(includeInDigest: false)` excludes it, zorphy#1273).
  ///
  /// Independent of [isIgnored]: an excluded field keeps its complete wire
  /// form, so a crash-recovery checkpoint restores it, while the durable
  /// identity hash skips it.
  final bool includeInDigest;

  /// Whether the declaration carries `@ZorphyRedacted()` (zorphy#969).
  ///
  /// The generated `toString()` prints `<redacted>` for such a field instead
  /// of its value, so a bearer secret never reaches a log line. Nothing else
  /// reads the flag: the wire form, equality, `copyWith` and the patch
  /// envelope are unchanged.
  final bool isRedacted;

  /// The source constructor's default for this field, as written (`0`,
  /// `'unknown'`), or `null` when the constructor has none.
  ///
  /// A generated `fromTrusted` makes every non-nullable field REQUIRED, so a
  /// root factory whose source declaration omitted a defaulted field could not
  /// redirect to it (#291). Carrying the default lets the emitter supply it in
  /// the body-factory fallback instead of emitting a call that cannot compile.
  final String? constructorDefault;

  /// The leaf's own static-member names, when the resolver could read them
  /// (`{'defaultP'}` for a leaf declaring `static const defaultP`), or the
  /// empty set otherwise (#609).
  ///
  /// A forwarded field-formal default that names one of these would not resolve
  /// in the generated union factory's scope, so the emitter refuses it. A bare
  /// identifier that is NOT among these — a library-level constant, visible in
  /// the generated shared part — is allowed through unchanged.
  final Set<String> staticMemberNames;

  /// Whether the declared type is an `enum` (issue #313).
  ///
  /// An enum is a leaf the wire carries by NAME and the mock seeder can
  /// enumerate: the boundary codec encodes `value.name` / decodes by name, and
  /// `MockData` seeds `EnumType.values[seed % length]`. Without this flag the
  /// codec treated the field as a plain scalar (a reified `is` test that
  /// records a TYPE violation for a wire string) and the seeder refused it as
  /// unseedable (throwing for a required field).
  final bool isEnum;

  /// The enum's member names, in declaration order, when [isEnum] is `true`
  /// (`['free', 'pro', 'enterprise']`), or `const []` otherwise.
  ///
  /// Carried from the analyzer `EnumElement` so the mock seeder enumerates real
  /// members without guessing and a `list(count:)` can cycle through every
  /// case (issue #313's v2-parity directive).
  final List<String> enumValues;

  /// Whether this field's type is on the `@ZorphyIntent` command-payload
  /// allowlist (issue #600): a core scalar, `DateTime`/`Duration`/`Uri`, an
  /// enum, a `@ZorphyValue` DTO, a `ZorphyPatch<T>` over a `@ZorphyEntity`, or
  /// a `List`/`Set`/`Map<String, V>` of those.
  ///
  /// Computed at field-build time from the analyzer `DartType` (the only place
  /// the entity/value/patch distinction is available); `ZORPHY_E004` reads this
  /// verdict instead of re-deriving it from the type's source text. A hand-built
  /// IR defaults it to `true` — only resolved source is ever checked.
  final bool hasCanonicalCommandForm;

  /// Whether this field's (base) type is a raw `@ZorphyEntity` (issue #600).
  ///
  /// Drives the `ZORPHY_E004` message wording only: an entity payload gets the
  /// "replace with `ZorphyPatch<…>`" fix line, an unknown class the generic
  /// one. Nothing else reads it.
  final bool isEntityTyped;

  /// The names of enum types used as an element/value of this field's
  /// collection type (`{'AccountTier'}` for a `List<AccountTier>` or a
  /// `Map<String, AccountTier>`), or the empty set otherwise.
  ///
  /// [isEnum] describes only a field typed directly by an enum. A collection
  /// element is a different type from the field itself, so the resolver walks
  /// the type arguments separately and records the enum names here. The
  /// boundary codec needs them to classify a collection element as an enum
  /// (issue #313 review: the element-level `enumValue` branches were otherwise
  /// unreachable and a `List<Enum>` reproduced the top-level Gap-1 bug).
  final Set<String> enumElementTypes;

  /// The enum type names in this field's type tree (own type or elements)
  /// that declare a complete wire codec — a static `fromWire(String)` AND an
  /// instance `toWire()` (issue #1719). The boundary codec encodes these via
  /// `toWire()` and decodes them via `fromWire` instead of by name/enumByName.
  /// Clean names (`$`-stripped, `?`-stripped), looked up by the emitter with
  /// `_stripNullable`.
  final Set<String> enumWireTypes;

  /// The names of types appearing in this field's type (itself or as a type
  /// argument) that declare a static `fromWire` - i.e. are Zorphy wire types of
  /// their own.
  ///
  /// The boundary codec decodes such a value through its own `fromWire` instead
  /// of a reified `is` test, which a nested entity/value could never satisfy
  /// (arrrrny/zorphy#1035).
  final Set<String> wireElementTypes;

  /// For each name in [wireElementTypes] that delegates its wire contract to a
  /// directly implemented interface, that interface's name
  /// (arrrrny/zorphy#1238).
  ///
  /// A GraphQL union root implements `<Union>GraphqlWire`, whose `fromWire`
  /// dispatches on `__typename`, while the root's own is the native `kind`
  /// codec. The boundary decoder prefers the interface codec and casts the
  /// decoded value back to the field type, so the field keeps the sealed
  /// root's type, mock seed and assignability. Empty when no such interface
  /// exists (or when more than one makes the choice ambiguous).
  final Map<String, String> wireInterfaceCodecs;

  /// The field's `@ZorphyMock` hint (`@ZorphyMock(preset: …)` or
  /// `@ZorphyMock(example: …)`), or `null` when it carries none (zorphy#1073).
  ///
  /// Carried on the IR so the mock emitter can consult it for EVERY field it
  /// seeds, including one whose type has no type-derived seed: the hint is an
  /// explicit author override, so it is applied before the type default is
  /// allowed to refuse. The composer also lifts these into the emitter's
  /// `mockSeeds` map, which stays the programmatic override for callers that
  /// build IR by hand.
  final ZorphyMock? mockHint;

  const ZorphyFieldIr({
    required this.name,
    required this.type,
    this.isNullable = false,
    this.suppressQuestionMark = false,
    this.isDomainBool = false,
    this.isRedacted = false,
    this.wireName,
    this.isIgnored = false,
    this.includeIfNull,
    this.unknownEnumValue,
    this.includeInDigest = true,
    this.constructorDefault,
    this.staticMemberNames = const {},
    this.isEnum = false,
    this.enumValues = const [],
    this.enumElementTypes = const {},
    this.enumWireTypes = const {},
    this.wireElementTypes = const {},
    this.wireInterfaceCodecs = const {},
    this.hasCanonicalCommandForm = true,
    this.isEntityTyped = false,
    this.mockHint,
  });

  /// Whether the emitted type text carries the source `?`.
  ///
  /// Only hand-built IR can suppress it; resolved source preserves nullable
  /// generic fields so generated constructors remain type-safe (#351).
  bool get emitsQuestionMark => isNullable && !suppressQuestionMark;

  /// Whether this field is a `bool` (and therefore a candidate flag).
  bool get isBool => type == 'bool';

  @override
  String toString() => '$type${emitsQuestionMark ? '?' : ''} $name';
}

/// One redirecting variant factory declared on a `@ZorphyUnion` root
/// (`factory $AppFailure.network({...}) = $NetworkFailure;`, issue #271).
///
/// The sealed root re-emits it as a `const factory <Union>.<name>({...}) = <Variant>.fromTrusted;` so a consumer can construct a variant through the
/// root — and Dart 3 dot-shorthand (`.network(...)`) resolves — without
/// importing the variant class or hand-writing a top-level wrapper.

/// Digest membership, kept beside the field it reads.
extension ZorphyNodeDigest on ZorphyNodeIr {
  /// Whether [field] participates in this node's `intentDigest()`.
  ///
  /// One predicate for the emitter and the resolver's diagnostics: an ignored
  /// field never participates, `@ZorphyField(includeInDigest: false)` excludes
  /// it, and a declared [identityFields] allowlist narrows the rest.
  bool digests(ZorphyFieldIr field) =>
      !field.isIgnored &&
      field.includeInDigest &&
      (identityFields.isEmpty || identityFields.contains(field.name));
}

/// Copy semantics for [ZorphyNodeIr], kept beside the field IR so both files
/// stay under the module ceiling.
extension ZorphyNodeIrCopy on ZorphyNodeIr {
  /// A copy with the named fields replaced, used by the resolver while it
  /// wires a tree up. Nodes are otherwise immutable, so a resolved IR is a
  /// value a caller can cache without a later mutation changing it.
  ///
  /// [principalKeyFields] clears to `const []` rather than "keep" semantics
  /// being lost: a node that moves out of an entity hierarchy must be able to
  /// drop its inherited identity, and a composite key must round-trip whole
  /// rather than being narrowed to one field. [replaySafe] uses a sentinel so
  /// `null` can mean "clear to null" rather than "keep".
  ZorphyNodeIr copyWith({
    List<ZorphyNodeIr>? superTypes,
    List<ZorphyNodeIr>? directSubTypes,
    List<ZorphyNodeIr>? allConcreteLeaves,
    String? discriminatorKey,
    List<String>? principalKeyFields,
    List<ZorphyIndexIr>? indexes,
    int? schemaVersion,
    Object? migrateWire = _unset,
    Object? migrateWireName = _unset,
    Object? replaySafe = _unset,
    List<String>? identityFields,
    ZorphyNodeIr? root,
    bool? isSealedRoot,
    bool? isAbstractIntermediate,
    bool? isConcreteLeaf,
    bool? isSyntheticLeaf,
    bool? isUnion,
    List<ZorphyFieldIr>? fields,
    List<String>? typeParameters,
    List<String>? declaredInterfaces,
    List<ZorphyVariantFactoryIr>? variantFactories,
    List<ZorphyUserMemberIr>? userMembers,
    List<ZorphyUserMemberIr>? computedGetters,
    Set<String>? variantsWithoutFromTrusted,
    List<ZorphyNamedConstructorIr>? namedConstructors,
    Object? superTypeArguments = _unset,
  }) {
    return ZorphyNodeIr(
      className: className,
      cleanName: cleanName,
      archetype: archetype,
      qualifiedName: qualifiedName,
      isSealedRoot: isSealedRoot ?? this.isSealedRoot,
      isAbstractIntermediate:
          isAbstractIntermediate ?? this.isAbstractIntermediate,
      isConcreteLeaf: isConcreteLeaf ?? this.isConcreteLeaf,
      superTypes: superTypes ?? this.superTypes,
      directSubTypes: directSubTypes ?? this.directSubTypes,
      allConcreteLeaves: allConcreteLeaves ?? this.allConcreteLeaves,
      discriminatorKey: discriminatorKey ?? this.discriminatorKey,
      discriminatorValue: discriminatorValue,
      principalKeyFields: principalKeyFields ?? this.principalKeyFields,
      indexes: indexes ?? this.indexes,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      migrateWire: identical(migrateWire, _unset)
          ? this.migrateWire
          : migrateWire
                as Map<String, Object?> Function(
                  Map<String, Object?> raw,
                  int fromVersion,
                )?,
      migrateWireName: identical(migrateWireName, _unset)
          ? this.migrateWireName
          : migrateWireName as String?,
      replaySafe: identical(replaySafe, _unset)
          ? this.replaySafe
          : replaySafe as bool?,
      intentName: intentName,
      identityFields: identityFields ?? this.identityFields,
      isSyntheticLeaf: isSyntheticLeaf ?? this.isSyntheticLeaf,
      isUnion: isUnion ?? this.isUnion,
      root: root ?? this.root,
      fields: fields ?? this.fields,
      typeParameters: typeParameters ?? this.typeParameters,
      declaredInterfaces: declaredInterfaces ?? this.declaredInterfaces,
      variantFactories: variantFactories ?? this.variantFactories,
      userMembers: userMembers ?? this.userMembers,
      computedGetters: computedGetters ?? this.computedGetters,
      variantsWithoutFromTrusted:
          variantsWithoutFromTrusted ?? this.variantsWithoutFromTrusted,
      // Not a `copyWith` parameter today: if one is added, thread it with
      // `?? this.constConstructorParams` so a null argument keeps the field.
      constConstructorParams: constConstructorParams,
      namedConstructors: namedConstructors ?? this.namedConstructors,
      superTypeArguments: identical(superTypeArguments, _unset)
          ? this.superTypeArguments
          : superTypeArguments as Map<String, List<String>>,
    );
  }
}
