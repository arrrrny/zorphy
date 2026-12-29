part of '../polymorphic_ir.dart';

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

  /// `ZORPHY_E011` — an `@ZorphyIntent` declaration implements an interface
  /// that both names its own type parameters (`Holder<T>` on `$Box<T>`) and
  /// declares members. The generated intent cannot prove it conforms to the
  /// substituted member types, so the clause is dropped rather than producing
  /// code that may not compile (#864 review). A marker generic interface is
  /// kept, since binding the type parameters is all it needs.
  ///
  /// Split out of `ZORPHY_E006` (issue #1453): E006 is reserved for the
  /// duplicate-intent-name condition so no wire code carries two meanings.
  e011InterfaceTypeParameter,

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

  /// `ZORPHY_E009` — a `@ZorphyIntent(identity: [...])` entry names no visible
  /// payload field, names an ignored one, or contradicts
  /// `@ZorphyField(includeInDigest: false)` (zorphy#1273). The identity is the
  /// durable hash a replay is keyed on, so a silently dropped entry would make
  /// two different intents digest alike.
  e009InvalidIntentIdentity,

  /// `ZORPHY_E010` — a `@ZorphyRedacted()` field is still hashed into the
  /// intent's identity digest (zorphy#1273). A secret must never reach a
  /// persisted digest, so the author has to exclude it explicitly.
  e010RedactedInDigest,

  /// `ZORPHY_L0_MISSING_DOLLAR_PREFIX` — an archetype class is declared
  /// without the `$` prefix (Layer 0, `validator.dart`; issue #599).
  l0MissingDollarPrefix,

  /// `ZORPHY_L0_MISSING_REPLAY_SAFE` — an `@ZorphyIntent` omits the required
  /// `replaySafe` argument (Layer 0, `validator.dart`).
  l0MissingReplaySafe,

  /// `ZORPHY_L0_MISSING_PART_DIRECTIVE` — a file declaring an archetype has
  /// no matching `part '<base>.zorphy.dart';` directive (Layer 0,
  /// `validator.dart`; issue #1453).
  l0MissingPartDirective,

  /// `ZORPHY_LINT_NO_BOOL_FLAGS` — a behavioral or lifecycle `bool` on a
  /// `@ZorphyState` / `@ZorphyIntent` / polymorphic variant (ISSUE-005, #180).
  ///
  /// A LINT code rather than an `E00N`: the namespace is the rule's, so a
  /// consumer matching on it is not tied to this generator's numbering.
  lintNoBoolFlags,

  /// `ZORPHY_W007` — a source still parameterizes its archetype base with the
  /// UNTYPED composite key `Map<String, Object?>` (zorphy#997). A warning with
  /// its own code: it must not reuse `e007InvalidIndex` (E007, an *error* for
  /// an `@ZorphyIndex` naming an absent field), so the CLI warning no longer
  /// collides with an error wire code (finding on #1453).
  w007LegacyCompositeKeyBase,

  /// `ZORPHY_W009` — a generic `@ZorphyEntity` (a class with type parameters)
  /// is reported as a warning (zorphy#1060), not `e009InvalidIntentIdentity`
  /// (E009, an *error* for an invalid `@ZorphyIntent(identity: …)` entry):
  /// the generic-entity condition got its own warning code (finding on #1453).
  w009GenericEntity,

  /// `ZORPHY_E012` — a `@ZorphyField(unknownEnumValue:)` constant whose enum
  /// does not match the field's enum type (#1452).
  e012UnknownEnumTypeMismatch,

  /// `ZORPHY_E013` — a mixin that contributes instance fields, or an
  /// extension-typed field, on an archetype spec (#1452).
  e013UnsupportedMixInOrExtension,

  /// `ZORPHY_E014` — a private member (`_secret`) on an archetype spec
  /// (#1452). Renumbered from E011: E011 is the interface-type-parameter
  /// drop (#1453); no two conditions share a wire code.
  e014PrivateField;

  /// The wire code (`ZORPHY_E001`, ...), stable across releases.
  ///
  /// The mapping lives on the enum so every layer — the Layer 0 validator and
  /// the generation-time resolver — derives its wire code from this one
  /// registry (issue #1453): no two conditions share a code, and the `E*`
  /// errors are kept distinct from the `LINT*` warning namespace.
  String get codeName => switch (this) {
    e001MissingPrincipalKey => 'ZORPHY_E001',
    e002MixedArchetypes => 'ZORPHY_E002',
    e003DuplicateDiscriminator => 'ZORPHY_E003',
    e004FieldNotEncodable => 'ZORPHY_E004',
    e005DiscriminatorCollision => 'ZORPHY_E005',
    e006DuplicateIntentName => 'ZORPHY_E006',
    e007InvalidIndex => 'ZORPHY_E007',
    e008DuplicateWireKey => 'ZORPHY_E008',
    e009InvalidIntentIdentity => 'ZORPHY_E009',
    e010RedactedInDigest => 'ZORPHY_E010',
    e011InterfaceTypeParameter => 'ZORPHY_E011',
    l0MissingDollarPrefix => 'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
    l0MissingReplaySafe => 'ZORPHY_L0_MISSING_REPLAY_SAFE',
    l0MissingPartDirective => 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
    lintNoBoolFlags => 'ZORPHY_LINT_NO_BOOL_FLAGS',
    w007LegacyCompositeKeyBase => 'ZORPHY_W007',
    w009GenericEntity => 'ZORPHY_W009',
    e012UnknownEnumTypeMismatch => 'ZORPHY_E012',
    e013UnsupportedMixInOrExtension => 'ZORPHY_E013',
    e014PrivateField => 'ZORPHY_E014',
  };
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

  /// The wire code, derived from the central registry (issue #1453).
  String get codeName => code.codeName;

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
