/// Zero-toggle polymorphic archetype annotations for Zorphy v3.0.0.
///
/// v3 drops every preset (`ZorphyPreset`) and every `generate*` boolean toggle.
/// Instead a class is annotated with exactly ONE archetype that names what the
/// class IS, and polymorphism is expressed declaratively through
/// [discriminator] and [explicitSubTypes] — there are no feature flags to get
/// out of sync.
///
/// The five archetypes:
/// - [ZorphyEntity] — an aggregate/event root with its own identity
///   ([principalKey]); subtypes inherit the key.
/// - [ZorphyState] — a mutable/composed state node in a sealed hierarchy.
/// - [ZorphyUnion] — a closed discriminated union of sibling variants.
/// - [ZorphyIntent] — a replay-safe command/intent envelope.
/// - [ZorphyValue] — an immutable value object (no identity).
library;

/// An aggregate/event root with its own identity.
///
/// [principalKey] names the id-bearing field (a `Symbol` of the field name, as
/// `#id`). It is required on the ROOT of an entity hierarchy and inherited by
/// every subtype. [discriminator] is the wire field that distinguishes sibling
/// subtypes, and [explicitSubTypes] lists subtypes the generator cannot infer
/// from the same-library sealed declarations (e.g. subtypes in another library).
final class ZorphyEntity {
  /// The principal-key field(s) of the root entity.
  ///
  /// A single `Symbol` (`#id`) names ONE id-bearing field — the v2 semantics,
  /// unchanged. An ordered `List<Symbol>` (`[#sellerId, #sku]`) names a
  /// COMPOSITE identity whose components are read together, in declaration
  /// order; a single symbol is exactly `[#id]` with one component, so no
  /// existing declaration changes meaning (issue #843).
  ///
  /// Required on the root; inherited by subtypes. `null` on a subtype means
  /// "inherit from the root".
  ///
  /// Declared as [Object] because a Dart annotation has no union type: the two
  /// legal shapes are a [Symbol] and a `List<Symbol>`, and
  /// [principalKeyComponents] normalizes them and rejects anything else. Both
  /// shapes are const-evaluable, which is what lets the analyzer read the
  /// declaration and the generator emit a `Map` key for it.
  final Object? principalKey;

  /// The wire field carrying the subtype tag during polymorphic dispatch.
  final String discriminator;

  /// Subtypes the generator cannot infer from same-library declarations.
  final List<Type> explicitSubTypes;

  /// The current schema version of the entity's wire envelope (default `1`).
  final int schemaVersion;

  /// Optional upcaster chain that upgrades a persisted wire map from
  /// [fromVersion] to [schemaVersion] prior to decoding.
  final Map<String, Object?> Function(
    Map<String, Object?> raw,
    int fromVersion,
  )?
  migrateWire;

  /// Optional `Symbol` (`#migrateEntity`) naming the top-level/static upcaster
  /// function in the declaring library.
  final Symbol? migrateWireName;

  const ZorphyEntity({
    this.principalKey,
    this.discriminator = 'kind',
    this.explicitSubTypes = const [],
    this.schemaVersion = 1,
    this.migrateWire,
    this.migrateWireName,
  });

  /// The principal-key components, normalized to an ordered list.
  ///
  /// `null` (no key declared) is the empty list, `#id` is `[#id]`, and
  /// `[#sellerId, #sku]` is itself. A value that is neither a [Symbol] nor a
  /// `List<Symbol>` is rejected here rather than being silently ignored: the
  /// annotation is a compile-time constant, so the generator's own reader is
  /// the only place a malformed key could otherwise survive.
  List<Symbol> get principalKeyComponents {
    final key = principalKey;
    if (key == null) return const <Symbol>[];
    if (key is Symbol) return <Symbol>[key];
    if (key is List<Symbol>) {
      // An explicitly empty list is a malformed identity: it names no component
      // while claiming to be a key. `null` (no key declared) stays the empty
      // list; `[]` is rejected rather than silently reading as no identity
      // (#1462).
      if (key.isEmpty) {
        throw ArgumentError.value(
          key,
          'principalKey',
          'must not be an empty list — an entity identity needs at least one '
              'component; omit principalKey for no identity',
        );
      }
      return List<Symbol>.unmodifiable(key);
    }
    throw ArgumentError.value(
      key,
      'principalKey',
      'must be a Symbol (#id) or an ordered List<Symbol> '
          '([#sellerId, #sku])',
    );
  }
}

/// A mutable/composed state node in a (possibly sealed) hierarchy.
final class ZorphyState {
  /// The wire field carrying the subtype tag during polymorphic dispatch.
  final String discriminator;

  /// Subtypes the generator cannot infer from same-library declarations.
  final List<Type> explicitSubTypes;

  const ZorphyState({
    this.discriminator = 'kind',
    this.explicitSubTypes = const [],
  });
}

/// A closed discriminated union of sibling variants.
final class ZorphyUnion {
  /// The wire field carrying the variant tag during polymorphic dispatch.
  final String discriminator;

  const ZorphyUnion({this.discriminator = 'kind'});
}

/// A command/intent envelope whose payloads are replayed across a boundary.
final class ZorphyIntent {
  /// Whether replaying this intent is side-effect-safe.
  ///
  /// REQUIRED — there is no default, so every intent must make the replay-safety
  /// decision explicit. Leaf subtypes may override it.
  final bool replaySafe;

  /// The intent's DECLARED wire/identity name (zorphy#844).
  ///
  /// The durable identity of a replayed intent, read at generation into
  /// `descriptor.intentName`. `null` (the default) means "the generated class
  /// name" — the same value `runtimeType.toString()` produced on the identity
  /// path before the descriptor existed, so a persisted intent name stays
  /// resolvable. It preserves the identity NAME only: the polymorphic wire tag
  /// is the snake_case discriminator value derived from the class name, so
  /// renaming the class can still change the tag and make the root `fromWire`
  /// reject payloads persisted under the old one.
  final String? name;

  /// The wire field carrying the subtype tag during polymorphic dispatch.
  final String discriminator;

  /// Subtypes the generator cannot infer from same-library declarations.
  final List<Type> explicitSubTypes;

  /// The payload fields that make up this intent's DURABLE IDENTITY, or `null`
  /// to let every digest-included field participate (zorphy#1273).
  ///
  /// Each entry is a `Symbol` naming a visible, non-ignored payload field
  /// (`identity: [#target, #refreshKey]`). `intentDigest()` hashes only these
  /// fields (plus the intent name), so it can equal a durable-task identity
  /// such as `@ZfaDurableTask(identity: [#target, #refreshKey])` even when the
  /// wire payload carries more (an ephemeral token, a refresh slot). The wire
  /// form is unaffected: `toWire()`/`fromWire()` keep every field.
  ///
  /// `null` and the empty list both mean "no selection of my own": the
  /// nearest ancestor's selection is inherited whole (a subtype that declares
  /// one replaces it), and every digest-included field participates only when
  /// no ancestor declares a selection either. A symbol that names no visible
  /// field, or an ignored one, is rejected at generation (ZORPHY_E009).
  final List<Symbol>? identity;

  const ZorphyIntent({
    required this.replaySafe,
    this.name,
    this.discriminator = 'kind',
    this.explicitSubTypes = const [],
    this.identity,
  });
}

/// An immutable value object with no identity of its own.
final class ZorphyValue {
  /// The wire field carrying the subtype tag during polymorphic dispatch.
  final String discriminator;

  /// Subtypes the generator cannot infer from same-library declarations.
  final List<Type> explicitSubTypes;

  const ZorphyValue({
    this.discriminator = 'kind',
    this.explicitSubTypes = const [],
  });
}

/// Field-level escape hatch from `ZORPHY_LINT_NO_BOOL_FLAGS` (ISSUE-005, #180).
///
/// A `bool` on a `@ZorphyState` / `@ZorphyIntent` / polymorphic variant is
/// reported by the generator when its NAME is a behavioral or lifecycle flag
/// (`isLoading`, `hasError`, `force*`, `skip*`, `silent`, ...): those exist to
/// model two commands or two states as one node, which is what polymorphic
/// subtypes and `AsyncSlice<T>` exist to replace.
///
/// It is a diagnostic on the resolved IR (`ZORPHY_LINT_NO_BOOL_FLAGS`), and
/// since #223 the production shared-part builder enforces it: the builder
/// resolves the library's `PolymorphicIr` and throws `InvalidGenerationSourceError` on
/// any diagnostic, so a flagged boolean fails the real `build_runner` run —
/// see `zorphy/lib/src/lints/no_bool_flags_lint.dart`.
///
/// A boolean that is genuinely part of the domain — `Product.inStock`,
/// `InteractiveUiNode.enabled` — is not a flag and must be able to say so.
/// The annotation works on both declaration forms the generator reads:
///
/// ```dart
/// @ZorphyState()
/// abstract class $UiNode {
///   @ZorphyDomainBool()
///   bool get isLoading; // an abstract getter — annotated on the getter
///
///   @ZorphyDomainBool()
///   final bool hasError; // a real field — annotated on the FIELD
/// }
/// ```
final class ZorphyDomainBool {
  /// Marks the annotated field/getter as a genuine domain boolean, exempting
  /// it from `ZORPHY_LINT_NO_BOOL_FLAGS`.
  const ZorphyDomainBool();
}

/// Field-level opt-out from `toString()` emission (zorphy#969).
///
/// A field or getter carrying `@ZorphyRedacted()` is printed as
/// `<redacted>` by the generated `toString()` instead of its value, so a
/// bearer secret (a cookie value, a token, a password) can never reach a log
/// line or a crash report. The annotation changes `toString()` ONLY: the
/// field keeps its wire form, its equality, its `copyWith` and its patch
/// semantics. Consumers cannot otherwise work around the leak without
/// hand-editing generated output (forbidden) or changing the field's type
/// (a wire-contract change).
///
/// ```dart
/// @ZorphyValue()
/// abstract class $CookieRecord {
///   String get name;
///   @ZorphyRedacted()
///   String get value; // a cookie's bearer secret
/// }
/// ```
final class ZorphyRedacted {
  /// Marks the annotated field/getter as sensitive to the `toString()`
  /// emitter.
  const ZorphyRedacted();
}

/// Field-level mock-data seed hint for mock-first generation.
///
/// Unlike the five archetypes, [ZorphyMock] annotates a FIELD, not a class: it
/// tells the mock generator what trusted seed to synthesize for that field.
/// [preset] is one of the constants in [ZorphyMockPresets] (other values are
/// passed through to the consumer's own seed registry); [example] is a literal
/// fallback used verbatim when no preset matches.
final class ZorphyMock {
  /// A named seed hint; see [ZorphyMockPresets] for the reserved names.
  ///
  /// The field stays a [String] rather than an enum so a consumer can register
  /// its own seeds. [ZorphyMockPresets.all] is the closed set the generator can
  /// warn on: a value outside it is a consumer-defined preset, not a typo it
  /// can reject on its own.
  final String? preset;

  /// A literal example value used verbatim as the seed when no preset applies.
  final Object? example;

  const ZorphyMock({this.preset, this.example});
}

/// The reserved [ZorphyMock.preset] names understood by the generator.
///
/// These are the presets every consumer gets without registering anything; any
/// other value is passed through to the consumer's own seed registry.
abstract final class ZorphyMockPresets {
  /// A syntactically valid email address.
  static const String email = 'email';

  /// A unique identifier string.
  static const String uuid = 'uuid';

  /// A monetary amount.
  static const String price = 'price';

  /// An absolute URL.
  static const String url = 'url';

  /// Every reserved preset name, for the generator's typo warning.
  static const List<String> all = <String>[email, uuid, price, url];
}
