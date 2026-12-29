part of '../polymorphic_ir.dart';

final class ZorphyNodeIr {
  /// The declared class name, `$`/`$$` prefixes included.
  final String className;

  /// The node's identity across libraries: `libraryUri#ClassName`.
  ///
  /// [className] alone is NOT unique — two libraries may declare the same
  /// `$UiState`, which is exactly why [PolymorphicIr.nodes] is keyed this
  /// way. A rule that dedupes a graph walk must dedupe on this, or the first
  /// same-named node silently hides every other one.
  final String qualifiedName;

  /// The generated class name, prefixes stripped.
  final String cleanName;

  /// Which archetype the declaration carried.
  final ArchetypeKind archetype;

  /// Whether this node is the root of its hierarchy.
  final bool isSealedRoot;

  /// Whether this node sits between a root and a leaf.
  final bool isAbstractIntermediate;

  /// Whether this node can be instantiated (no subtype below it).
  final bool isConcreteLeaf;

  /// The transitive `$Parent` interfaces, nearest first.
  final List<ZorphyNodeIr> superTypes;

  /// The nodes that name this one in their `implements` clause.
  final List<ZorphyNodeIr> directSubTypes;

  /// Every instantiating node below this one, depth-first.
  final List<ZorphyNodeIr> allConcreteLeaves;

  /// The wire field carrying the subtype tag (`ZorphyEntity.discriminator`).
  ///
  /// Owned by the hierarchy ROOT and inherited by every node below it: a
  /// hierarchy that dispatched on two different keys could never round-trip.
  final String discriminatorKey;

  /// This node's wire value in [discriminatorKey], snake_case by default.
  final String discriminatorValue;

  /// The inherited identity field names, in DECLARATION order — one entry for
  /// a scalar `principalKey: #id`, several for a composite
  /// `principalKey: [#sellerId, #sku]`. Empty outside an entity hierarchy
  /// (issue #843).
  final List<String> principalKeyFields;

  /// The SCALAR identity field name, or `null` when the node has no identity
  /// or a COMPOSITE one.
  ///
  /// Emitters that can only express one identity field read this; anything
  /// that must work for both forms reads [principalKeyFields].
  String? get principalKey =>
      principalKeyFields.length == 1 ? principalKeyFields.single : null;

  /// The indexes DECLARED on this entity, in declaration order (issue #996).
  ///
  /// Empty outside an entity or for an entity that declares none. Each entry
  /// names ordered component fields; the descriptor exposes the resolved
  /// [ZorphyIndex] list and `<Entity>Indexes` emits one constant per entry.
  final List<ZorphyIndexIr> indexes;

  /// The current schema version of the entity's wire envelope (default `1`).
  final int schemaVersion;

  /// Optional upcaster chain that upgrades a persisted wire map from
  /// [fromVersion] to [schemaVersion] prior to decoding.
  final Map<String, Object?> Function(
    Map<String, Object?> raw,
    int fromVersion,
  )?
  migrateWire;

  /// Optional name of the top-level/static upcaster function in the library.
  final String? migrateWireName;

  /// The replay-safety decision for this node, `null` outside an intent
  /// hierarchy.
  final bool? replaySafe;

  /// The intent's DECLARED wire/identity name (zorphy#844), `null` outside an
  /// intent hierarchy.
  ///
  /// Resolved once, by [HierarchyResolver], from `@ZorphyIntent(name: ...)`
  /// with the generated class name as the default, so a runtime marker and the
  /// generated `descriptor.intentName` can never disagree. It is the durable
  /// identity a replay is keyed on — deliberately NOT
  /// [discriminatorValue], which is the polymorphic dispatch tag and stays
  /// snake_case whatever the class is called.
  final String? intentName;

  /// The payload field names that make up this intent's DURABLE IDENTITY
  /// (`@ZorphyIntent(identity: [#target, #refreshKey])`), inherited whole from
  /// the nearest ancestor that declares one (zorphy#1273).
  ///
  /// Empty means "no declared identity": every digest-included payload field
  /// participates. Non-empty is an allowlist for `intentDigest()` only; the
  /// wire payload is unaffected.
  final List<String> identityFields;

  /// Whether this node was lowered from a `@ZorphyUnion` factory variant.
  final bool isSyntheticLeaf;

  /// Whether this node belongs to a `@ZorphyUnion` hierarchy — the union root
  /// itself, or any of its variants (ISSUE-005, #180).
  ///
  /// `@ZorphyUnion` lowers to [ArchetypeKind.value], so without this flag the
  /// two value shapes are indistinguishable to a rule that must treat a union
  /// as the replacement for the flags its variants may not carry.
  final bool isUnion;

  /// The root of this node's hierarchy; unset on the root itself.
  final ZorphyNodeIr? root;

  /// The fields this node DECLARES itself (`String get productId;`), in
  /// declaration order.
  ///
  /// Inherited fields are NOT copied down. A consumer assembling a leaf's
  /// whole payload walks the node itself first and then its `superTypes`
  /// NEAREST-first, so the leaf's own declaration wins when a name is
  /// redeclared further up the chain (the emitter's `_payloadFields` keeps
  /// the first declaration of a name and drops the rest). Nearest-first is the
  /// intended precedence — do not "fix" an emitter that lets the leaf win to
  /// match a root-first reading of this comment.
  final List<ZorphyFieldIr> fields;

  /// The declaration's type parameters, bounds included (`T extends num`),
  /// empty for a non-generic node.
  ///
  /// The analyzer keeps these OFF [className] (`element.name` is the bare
  /// `$Box`), so an emitter that must know whether a node is generic cannot
  /// infer it from the name — it has to read this field. `PolymorphicIr`
  /// carries them per node for exactly that reason: an emitter that can only
  /// produce source for a non-generic class fails closed here instead of
  /// emitting `class Box<T>MockData`.
  final List<String> typeParameters;

  /// The non-archetype interfaces the DECLARATION itself implements, as
  /// source type text (`KernelContract`, `Container<T>`), in declaration
  /// order (#864).
  ///
  /// [superTypes] is the archetype HIERARCHY (other zorphy nodes), so a plain
  /// interface written on the hand-written `$Name` declaration
  /// (`abstract class $LoadPriceIntent implements ZfaReplayDeclaringIntent`)
  /// has no home there and was silently dropped. This field carries exactly
  /// those clauses so an emitter can re-declare them on the generated class:
  /// interfaces whose element is itself an archetype declaration are excluded
  /// (the hierarchy already lowers them to their generated names), and the
  /// `$`-prefix convention is preserved verbatim — the text is the type as the
  /// author wrote it, resolved against the owning library's imports.
  final List<String> declaredInterfaces;

  /// The node's direct super-types keyed by clean name, with the use-site type
  /// arguments (`$IntBox implements $Box<int>` records `Box -> ['int']`).
  ///
  /// `superTypes` carries the parent NODES but not the `Box<int>` binding, so
  /// without this a non-generic concrete instantiation of a generic parent was
  /// pruned with zero diagnostic (#1452).
  final Map<String, List<String>> superTypeArguments;

  /// The redirecting variant factories the `@ZorphyUnion` source declared
  /// (`factory $AppFailure.network(...) = $NetworkFailure;`), in declaration
  /// order. Empty on every node except a union ROOT (issue #271).
  final List<ZorphyVariantFactoryIr> variantFactories;

  /// The user-declared `static` methods and body `factory` constructors the
  /// `@ZorphyUnion` source declared, in declaration order. Empty on every node
  /// except a union ROOT (issue #271).
  final List<ZorphyUserMemberIr> userMembers;

  /// The getters this declaration COMPUTES (a getter with a body,
  /// `String? get documentId => null;`) rather than stores, in declaration
  /// order (issue #972).
  ///
  /// A computed getter is not a payload field: it carries no constructor
  /// parameter, no wire key, and no `copyWith`/lens/descriptor entry. It is
  /// emitted verbatim on the generated class so the variant's documented
  /// invariant survives, and [isComputedMember] hides the same name on every
  /// descendant so an ancestor's abstract declaration is never re-stored
  /// below it. Each entry is a [ZorphyUserMemberIr] with no parameters and
  /// `isFactory: false`.
  final List<ZorphyUserMemberIr> computedGetters;

  /// The clean names of this union's variants whose SOURCE class declares no
  /// `fromTrusted` (issue #293).
  ///
  /// A user body factory on the root constructs a variant the way the source
  /// declares it — `$NetworkFailure(message: message)` — because that is the
  /// only constructor the source has. The GENERATED leaf exposes the trusted
  /// constructor as `fromTrusted` (#178) and no unnamed one, so the forwarded
  /// body has to target `NetworkFailure.fromTrusted(...)` instead. The emitter
  /// consults this set while rewriting `$Variant` tokens in forwarded bodies; a
  /// variant that DOES declare `fromTrusted` on the source keeps the plain
  /// `$Variant` → `Variant` lowering. Empty on non-union nodes.
  final Set<String> variantsWithoutFromTrusted;

  /// The parameter list of the `const` UNNAMED constructor this node's source
  /// declares, or `null` when it declares none (issue #823).
  ///
  /// A spec may write `const $ZfaRoute({required this.path, this.middleware =`
  /// `const <Type>[]})` to make its archetype const-constructible — the shape a
  /// Dart annotation needs. The generated concrete class exposes only
  /// `fromTrusted`, which cannot be `const` while it snapshots a collection
  /// field, so the emitter mirrors THIS list onto the concrete class as a
  /// second, non-snapshotting `const` constructor.
  ///
  /// `null` (the default) is "the spec declared no const unnamed constructor",
  /// which is every spec that predates #823: it keeps the generated surface
  /// byte-identical. A non-null empty list is a declared `const $X();`.
  final List<ZorphyUserParamIr>? constConstructorParams;

  /// The NAMED constructors this node's source declares, in declaration
  /// order (issue #1169). Empty outside a value archetype.
  ///
  /// A value spec's named constructors (`const $Config.mockFirst(...)`,
  /// `const factory $Config.live(...) = $Config;`) are the author's
  /// convenience API. The generated concrete class mirrors them beside
  /// `fromTrusted`, and each entry carries the whole declaration (parameters,
  /// initializer list, redirect target, documentation) so nothing is
  /// re-derived from the element model, which does not expose it.
  final List<ZorphyNamedConstructorIr> namedConstructors;

  const ZorphyNodeIr({
    required this.className,
    required this.cleanName,
    required this.archetype,
    required this.isSealedRoot,
    required this.isAbstractIntermediate,
    required this.isConcreteLeaf,
    required this.superTypes,
    required this.directSubTypes,
    required this.allConcreteLeaves,
    required this.discriminatorKey,
    required this.discriminatorValue,
    this.qualifiedName = '',
    this.principalKeyFields = const [],
    this.indexes = const [],
    this.schemaVersion = 1,
    this.migrateWire,
    this.migrateWireName,
    this.replaySafe,
    this.intentName,
    this.identityFields = const [],
    this.isSyntheticLeaf = false,
    this.isUnion = false,
    this.root,
    this.fields = const [],
    this.typeParameters = const [],
    this.declaredInterfaces = const [],
    this.superTypeArguments = const {},
    this.variantFactories = const [],
    this.userMembers = const [],
    this.computedGetters = const [],
    this.variantsWithoutFromTrusted = const {},
    this.constConstructorParams,
    this.namedConstructors = const [],
  });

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

  @override
  String toString() =>
      '${archetype.name}:$cleanName($discriminatorKey=$discriminatorValue)';
}

/// The parsed polymorphic graph of one library (or library set).
