/// The unified polymorphic IR for Zorphy v3.0.0 (ISSUE-002, #177).
///
/// Every parsed declaration — annotated with `@ZorphyEntity`,
/// `@ZorphyState`, `@ZorphyUnion`, `@ZorphyIntent` or `@ZorphyValue` — lowers
/// to exactly one [ZorphyNodeIr]. A polymorphic hierarchy is the tree of those
/// nodes: one [PolymorphicIr] per library set, with one or more sealed roots.
///
/// `@ZorphyUnion` does NOT get a representation of its own: its factory
/// variants lower into the same [ZorphyNodeIr] shape as an `implements
/// $Parent` hierarchy, so every downstream emitter reads one structure. The
/// issue's acceptance criterion — "both forms produce identical
/// `PolymorphicIr` structures" — is a property of this file.
///
/// Nothing here emits code or mutates elements: the IR is pure data, built by
/// `HierarchyResolver`. Emission lives in the `code_builder` layer.
library;

import 'package:zorphy_annotation/zorphy_annotation.dart';

/// Sentinel for `copyWith`'s nullable parameters: lets `null` mean "clear to
/// null" rather than "keep the current value".
const Object _unset = Object();

/// The archetype a node was declared with.
enum ArchetypeKind {
  /// `@ZorphyEntity` — an aggregate/event root with its own identity.
  entity,

  /// `@ZorphyState` — a mutable/composed state node.
  state,

  /// `@ZorphyIntent` — a replay-safe command/intent envelope.
  intent,

  /// `@ZorphyValue` — an immutable value object with no identity.
  ///
  /// `@ZorphyUnion` lowers to this archetype: a union is a closed set of
  /// value variants, and it carries no principal key.
  value,
}

/// The compile-time diagnostics the parser reports (issue #177 §2).
///
/// Each code is a named, stable contract: the emitter layer maps it to an
/// `InvalidGenerationSourceError` and its message is built by
/// [ZorphyDiagnostic.render].
enum ZorphyDiagnosticCode {
  /// `ZORPHY_E001` — root `@ZorphyEntity` missing `principalKey`, the named
  /// field is missing / nullable / not a `String` or `int`, or an archetype
  /// class is declared without the `$` prefix (issue #599).
  e001MissingPrincipalKey,

  /// `ZORPHY_E002` — a subtype mixes incompatible archetypes (e.g. a
  /// `@ZorphyEntity` implementing a `@ZorphyValue`).
  e002MixedArchetypes,

  /// `ZORPHY_E003` — two nodes in one hierarchy share a `discriminatorValue`.
  e003DuplicateDiscriminator,

  /// `ZORPHY_E004` — an `@ZorphyIntent` field's type has no canonical JSON
  /// form, so a generated `toWire`/`intentDigest` could only throw at call
  /// time. Reported at generation instead.
  e004FieldNotEncodable,

  /// `ZORPHY_E005` — an `@ZorphyIntent` payload field is named after the
  /// hierarchy's `discriminatorKey`, so the wire tag and the field would
  /// collide and the intent name would be lost from `toWire()`.
  e005DiscriminatorCollision,

  /// `ZORPHY_E006` — an `@ZorphyIntent` declaration implements an interface
  /// that both names its own type parameters (`Holder<T>` on `$Box<T>`) and
  /// declares members. The generated intent cannot prove it conforms to the
  /// substituted member types, so the clause is dropped rather than producing
  /// code that may not compile (#864 review). A marker generic interface is
  /// kept, since binding the type parameters is all it needs.
  e006InterfaceTypeParameter,

  /// `ZORPHY_E006` — two intent nodes in one hierarchy resolve to the same
  /// durable intent name, or an intent resolves an empty one. The name is the
  /// identity a replay is keyed on (`intentDigest()`, descriptor-based
  /// registration), so an empty or shared name silently makes two intents
  /// indistinguishable.
  e006DuplicateIntentName,

  /// `ZORPHY_E007` — an `@ZorphyIndex` names a field the entity does not
  /// declare, or lists one component twice (issue #996).
  e007InvalidIndex,

  /// `ZORPHY_E008` — two fields in one node's wire surface resolve to the
  /// same wire key (`@ZorphyField(wireName: …)` makes the key user-declared),
  /// so `toWire` would write one key twice and `fromWire` would read both
  /// fields from it (zorphy#1025 review).
  e008DuplicateWireKey,

  /// `ZORPHY_LINT_NO_BOOL_FLAGS` — a behavioral or lifecycle `bool` on a
  /// `@ZorphyState` / `@ZorphyIntent` / polymorphic variant (ISSUE-005, #180).
  ///
  /// A LINT code rather than an `E00N`: the namespace is the rule's, so a
  /// consumer matching on it is not tied to this generator's numbering.
  lintNoBoolFlags,
}

/// One diagnostic raised while resolving a hierarchy.
final class ZorphyDiagnostic {
  /// The stable code (`ZORPHY_E001`..`ZORPHY_E003`).
  final ZorphyDiagnosticCode code;

  /// The `$`-prefixed class name the diagnostic is about.
  final String nodeName;

  /// Human-readable detail, with no trailing period.
  final String message;

  /// The 1-based line of [nodeName] in its declaring file, when known.
  final int? line;

  /// The 1-based column of [nodeName] in its declaring file, when known.
  final int? column;

  const ZorphyDiagnostic({
    required this.code,
    required this.nodeName,
    required this.message,
    this.line,
    this.column,
  });

  /// The wire code (`ZORPHY_E001`, ...), stable across releases.
  String get codeName => switch (code) {
    ZorphyDiagnosticCode.e001MissingPrincipalKey => 'ZORPHY_E001',
    ZorphyDiagnosticCode.e002MixedArchetypes => 'ZORPHY_E002',
    ZorphyDiagnosticCode.e003DuplicateDiscriminator => 'ZORPHY_E003',
    ZorphyDiagnosticCode.e004FieldNotEncodable => 'ZORPHY_E004',
    ZorphyDiagnosticCode.e005DiscriminatorCollision => 'ZORPHY_E005',
    ZorphyDiagnosticCode.e006InterfaceTypeParameter => 'ZORPHY_E006',
    ZorphyDiagnosticCode.e006DuplicateIntentName => 'ZORPHY_E006',
    ZorphyDiagnosticCode.e007InvalidIndex => 'ZORPHY_E007',
    ZorphyDiagnosticCode.e008DuplicateWireKey => 'ZORPHY_E008',
    ZorphyDiagnosticCode.lintNoBoolFlags => 'ZORPHY_LINT_NO_BOOL_FLAGS',
  };

  /// Whether this diagnostic blocks generation.
  ///
  /// All codes do today; the getter exists so a future advisory code does not
  /// have to change every caller.
  bool get isError => true;

  /// `ZORPHY_E001: $Product — message`
  String render() {
    final buf = StringBuffer('$codeName: $nodeName — $message');
    if (line != null && column != null) {
      buf.write(' ($line:$column)');
    }
    return buf.toString();
  }

  @override
  String toString() => render();
}

/// One field a node declares (`String get productId;`).
///
/// [type] is the field's type as written, so the emitter can declare the
/// generated property and its constructor parameter with the same text a
/// consumer already writes in the abstract declaration.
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

  /// The names of types appearing in this field's type (itself or as a type
  /// argument) that declare a static `fromWire` - i.e. are Zorphy wire types of
  /// their own.
  ///
  /// The boundary codec decodes such a value through its own `fromWire` instead
  /// of a reified `is` test, which a nested entity/value could never satisfy
  /// (arrrrny/zorphy#1035).
  final Set<String> wireElementTypes;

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
    this.constructorDefault,
    this.staticMemberNames = const {},
    this.isEnum = false,
    this.enumValues = const [],
    this.enumElementTypes = const {},
    this.wireElementTypes = const {},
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
final class ZorphyVariantFactoryIr {
  /// The factory's name on the root (`network`), without the class prefix.
  final String name;

  /// The variant class the factory redirects to, prefixes included
  /// (`$NetworkFailure`) — the emitter lowers it the same way every other
  /// `$`-prefixed name is lowered.
  final String variantClassName;

  /// The factory's parameters EXACTLY as the source declared them (names,
  /// requiredness, defaults), or `const []` when the IR was built without the
  /// analyzer element.
  ///
  /// The declaration is the contract: `bool isRetryable = false` on the source
  /// factory must stay optional on the generated one, instead of being
  /// re-derived from the variant's fields where every non-nullable field
  /// becomes `required` (#290). The emitter falls back to the field-derived
  /// list only when declaration metadata is UNAVAILABLE — see
  /// [hasDeclaredParameters].
  final List<ZorphyUserParamIr> parameters;

  /// Whether [parameters] came from a real source declaration.
  ///
  /// `[]` is ambiguous: it is both an explicitly empty declaration
  /// (`factory $State.idle() = $Idle`) and the "no analyzer element" sentinel
  /// used by hand-built IR. Conflating the two made the emitter generate
  /// `idle({required int count})` for an author who wrote `idle()` (#291).
  /// The parser sets this to `true`; hand-built IR leaves it `false` and keeps
  /// the field-derived fallback.
  final bool hasDeclaredParameters;

  const ZorphyVariantFactoryIr({
    required this.name,
    required this.variantClassName,
    this.parameters = const [],
    this.hasDeclaredParameters = false,
  });

  @override
  String toString() => '$name = $variantClassName';
}

/// One user-declared member a `@ZorphyUnion` root carries onto its generated
/// sealed class (issue #271): a `static` method or a body `factory`
/// constructor.
///
/// The SIGNATURE is structured data read from the analyzer element (lossless),
/// so the emitter rebuilds it as a `code_builder` [Method]/[Constructor]. The
/// BODY cannot be rebuilt from the AST without loss, so its ORIGINAL source
/// text is carried in [bodySource] and spliced through a `code_builder` `Code`
/// after the emitter rewrites `$Variant` identifiers to `Variant`.
final class ZorphyUserMemberIr {
  /// The member's name (`from`, `describe`); `''` for an unnamed factory.
  final String name;

  /// Whether this is a body `factory` constructor (true) or a `static` method
  /// (false).
  final bool isFactory;

  /// The method's return type as source text (`String`), or `null` for a
  /// factory.
  final String? returnType;

  /// The method's type parameters as source text (`T extends num`), empty for
  /// a non-generic member.
  final List<String> typeParameters;

  /// The member's formal parameters, in declaration order.
  final List<ZorphyUserParamIr> parameters;

  /// The member's ORIGINAL body source text, `$Variant` references included —
  /// a block body WITHOUT its outer braces, or an expression body WITHOUT the
  /// leading `=>` / trailing `;`.
  final String bodySource;

  /// Whether the body was an expression body (`=> expr`) rather than a block
  /// (`{ ... }`).
  final bool bodyIsLambda;

  const ZorphyUserMemberIr({
    required this.name,
    required this.isFactory,
    required this.returnType,
    required this.typeParameters,
    required this.parameters,
    required this.bodySource,
    required this.bodyIsLambda,
  });

  @override
  String toString() => name;
}

/// One formal parameter of a [ZorphyUserMemberIr].
final class ZorphyUserParamIr {
  /// The parameter name.
  final String name;

  /// The declared type as source text (`String`, `StackTrace?`), or `null`
  /// when the parameter has no explicit type.
  final String? type;

  /// Whether the parameter is named (`{ ... }`).
  final bool isNamed;

  /// Whether a named parameter is required.
  final bool isRequired;

  /// Whether the parameter is an optional positional (`[ ... ]`).
  final bool isOptionalPositional;

  /// The default-value source text (`3`), or `null` when there is none.
  final String? defaultValue;

  const ZorphyUserParamIr({
    required this.name,
    required this.type,
    required this.isNamed,
    required this.isRequired,
    required this.isOptionalPositional,
    required this.defaultValue,
  });
}

/// One index DECLARED on an entity with `@ZorphyIndex` (issue #996).
///
/// [fields] is the ordered component list the annotation declared; [name] is
/// the declared override, `null` when the generator derives the joined field
/// names. [unique] is the annotation's tuple-uniqueness flag.
final class ZorphyIndexIr {
  /// The declared index name, or `null` for the joined-field-name default.
  final String? name;

  /// The ordered component field names.
  final List<String> fields;

  /// Whether the index enforces tuple uniqueness.
  final bool unique;

  /// Whether the annotation declared a component that is not a `Symbol`.
  ///
  /// The parser keeps the valid components and flags the rest here instead of
  /// dropping them silently: an index that narrowed to a subset of what the
  /// user wrote (or to nothing at all) would otherwise emit a tuple that is
  /// not the declared one, with no diagnostic (issue #996).
  final bool malformed;

  const ZorphyIndexIr({
    this.name,
    required this.fields,
    this.unique = false,
    this.malformed = false,
  });

  /// The effective Dart member name: the declared name, or the camel-joined
  /// component names (`sellerId` + `channel` -> `sellerIdChannel`).
  String get effectiveName {
    final declared = name;
    if (declared != null && declared.isNotEmpty) return declared;
    if (fields.isEmpty) return '';
    final buffer = StringBuffer(fields.first);
    for (final field in fields.skip(1)) {
      buffer
        ..write(field.isEmpty ? '' : field[0].toUpperCase())
        ..write(field.isEmpty ? '' : field.substring(1));
    }
    return buffer.toString();
  }
}

/// One node of a polymorphic hierarchy.
///
/// A node keeps BOTH names: [className] is the declared identifier
/// (`$UiNode`, `$$UiNode`), and [cleanName] is the generated class name
/// (`UiNode`) — the same split `ClassMetadata` uses, so emitters read the
/// field they need without re-deriving it.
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

  /// Whether [name] is computed as a getter by this node or any ancestor.
  ///
  /// Emitters that assemble a node's effective payload (own fields first,
  /// then each ancestor's) use this to skip an ancestor's stored declaration
  /// of a name this node computes instead.
  bool isComputedMember(String name) {
    for (final getter in computedGetters) {
      if (getter.name == name) return true;
    }
    for (final ancestor in superTypes) {
      for (final getter in ancestor.computedGetters) {
        if (getter.name == name) return true;
      }
    }
    return false;
  }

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
  /// A spec may write `const $ZfaRoute({required this.path, this.middleware =
  /// const <Type>[]})` to make its archetype const-constructible — the shape a
  /// Dart annotation needs. The generated concrete class exposes only
  /// `fromTrusted`, which cannot be `const` while it snapshots a collection
  /// field, so the emitter mirrors THIS list onto the concrete class as a
  /// second, non-snapshotting `const` constructor.
  ///
  /// `null` (the default) is "the spec declared no const unnamed constructor",
  /// which is every spec that predates #823: it keeps the generated surface
  /// byte-identical. A non-null empty list is a declared `const $X();`.
  final List<ZorphyUserParamIr>? constConstructorParams;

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
    this.isSyntheticLeaf = false,
    this.isUnion = false,
    this.root,
    this.fields = const [],
    this.typeParameters = const [],
    this.declaredInterfaces = const [],
    this.variantFactories = const [],
    this.userMembers = const [],
    this.computedGetters = const [],
    this.variantsWithoutFromTrusted = const {},
    this.constConstructorParams,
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
      // `?? this.` like every neighbour, not a bare forward: this field is
      // not a `copyWith` parameter today, and the moment one of that name is
      // added, the bare form would start forwarding it and
      // `copyWith(isUnion: true)` would silently clear the mirroring.
      constConstructorParams:
          constConstructorParams ?? this.constConstructorParams,
    );
  }

  @override
  String toString() =>
      '${archetype.name}:$cleanName($discriminatorKey=$discriminatorValue)';
}

/// The parsed polymorphic graph of one library (or library set).
final class PolymorphicIr {
  /// Every node in the graph, keyed by qualified name
  /// (`libraryUri#ClassName`) so two libraries may declare same-named
  /// classes without one silently winning. A caller that knows the class
  /// name can still reach a node through [nodeFor].
  final Map<String, ZorphyNodeIr> nodes;

  /// The hierarchy roots, in declaration order.
  final List<ZorphyNodeIr> roots;

  /// Every diagnostic found while resolving, in discovery order.
  final List<ZorphyDiagnostic> diagnostics;

  const PolymorphicIr({
    required this.nodes,
    required this.roots,
    required this.diagnostics,
  });

  /// An empty graph — a library with no archetype annotations.
  static const PolymorphicIr empty = PolymorphicIr(
    nodes: {},
    roots: [],
    diagnostics: [],
  );

  /// Whether any diagnostic would block generation.
  bool get hasErrors => diagnostics.any((d) => d.isError);

  /// The ROOT node whose clean name is [cleanName], or `null`.
  ///
  /// Matching on the clean name is what the issue's fixtures describe
  /// (`rootFor('UiNode')`), and it is unambiguous inside one hierarchy.
  ZorphyNodeIr? rootFor(String cleanName) {
    for (final root in roots) {
      if (root.cleanName == cleanName) return root;
    }
    return null;
  }

  /// The node declared as [className] (prefixes included), or `null`.
  ///
  /// The map is keyed by qualified name, so a bare class name is resolved by
  /// a scan — unique in a single-library graph, and the first match in a
  /// multi-library one. Callers that need a specific library's node should
  /// key by `libraryUri#ClassName` directly.
  ZorphyNodeIr? nodeFor(String className) {
    final direct = nodes[className];
    if (direct != null) return direct;
    for (final node in nodes.values) {
      if (node.className == className) return node;
    }
    return null;
  }
}
