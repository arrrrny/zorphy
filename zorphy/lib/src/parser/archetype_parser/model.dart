part of '../archetype_parser.dart';

/// A member body's source and whether it was an expression body (`=>`).
final class ZorphyMemberBody {
  final String source;
  final bool isLambda;
  const ZorphyMemberBody(this.source, this.isLambda);
}

/// The five v3 archetype annotations, as analyzable type checkers.
///
/// `ZorphyUnion` lowers to [ArchetypeKind.value]: a union carries no
/// principal key and its variants are value nodes.
final class ZorphyArchetype {
  const ZorphyArchetype._(this.kind, this.checker);

  /// The archetype a node with this annotation lowers to.
  final ArchetypeKind kind;

  /// The source-level annotation this archetype is detected by.
  final TypeChecker checker;

  /// `@ZorphyEntity(principalKey: #id, ...)`.
  static const entity = ZorphyArchetype._(
    ArchetypeKind.entity,
    TypeChecker.fromUrl(
      'package:zorphy_annotation/src/archetypes.dart#ZorphyEntity',
    ),
  );

  /// `@ZorphyState()`.
  static const state = ZorphyArchetype._(
    ArchetypeKind.state,
    TypeChecker.fromUrl(
      'package:zorphy_annotation/src/archetypes.dart#ZorphyState',
    ),
  );

  /// `@ZorphyUnion()` — lowers to [ArchetypeKind.value].
  static const union = ZorphyArchetype._(
    ArchetypeKind.value,
    TypeChecker.fromUrl(
      'package:zorphy_annotation/src/archetypes.dart#ZorphyUnion',
    ),
  );

  /// `@ZorphyIntent(replaySafe: ...)`.
  static const intent = ZorphyArchetype._(
    ArchetypeKind.intent,
    TypeChecker.fromUrl(
      'package:zorphy_annotation/src/archetypes.dart#ZorphyIntent',
    ),
  );

  /// `@ZorphyValue()`.
  static const value = ZorphyArchetype._(
    ArchetypeKind.value,
    TypeChecker.fromUrl(
      'package:zorphy_annotation/src/archetypes.dart#ZorphyValue',
    ),
  );

  /// Every archetype, in detection order.
  ///
  /// `ZorphyUnion` and `ZorphyValue` share [ArchetypeKind.value], and a union
  /// is tested after `ZorphyValue` because a class can only carry one of the
  /// five — the order is therefore arbitrary between them, and `isUnion`
  /// records which annotation actually matched.
  static const all = <ZorphyArchetype>[entity, state, intent, value, union];
}

/// `@ZorphyDomainBool()` — the field-level escape hatch from
/// `ZORPHY_LINT_NO_BOOL_FLAGS` (ISSUE-005, #180).
///
/// Read here rather than in the lint because this file is the ONE place the
/// parser touches annotation objects; the lint consumes the lowered
/// [ZorphyFieldIr.isDomainBool] flag and never sees an element.
const TypeChecker zorphyDomainBoolChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/archetypes.dart#ZorphyDomainBool',
);

/// `@ZorphyRedacted()` — the field-level opt-out from `toString()` emission
/// (zorphy#969).
///
/// Read here for the same reason as [zorphyDomainBoolChecker]: this file is
/// the ONE place the parser touches annotation objects, and the emitter
/// consumes the lowered [ZorphyFieldIr.isRedacted] flag instead of an element.
const TypeChecker zorphyRedactedChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/archetypes.dart#ZorphyRedacted',
);

/// `@ZorphyMock(preset:, example:)` — the field-level mock seed hint
/// (zorphy#1073).
///
/// Read here for the same reason as [zorphyRedactedChecker]: this file is the
/// ONE place the parser touches annotation objects, and the mock emitter
/// consumes the lowered [ZorphyFieldIr.mockHint] instead of an element.
const TypeChecker zorphyMockChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/archetypes.dart#ZorphyMock',
);

/// `@ZorphyField(wireName:, ignore:)` — the first-party field wire metadata
/// annotation (zorphy#1025, Decision 3).
///
/// It doubles as the runtime field descriptor (`ZorphyField<T, V>`) in the same
/// library, exactly like [zorphyIndexChecker]'s annotation/runtime pair: Dart
/// has one namespace per library, so one class serves both forms.
const TypeChecker zorphyFieldChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/zorphy_field.dart#ZorphyField',
);

/// `@JsonKey(name: …, ignore: …)` from `package:json_annotation`.
///
/// Recognized by URI (never a compile-time dependency): `zorphy_annotation`
/// carries no `json_annotation` import, and the generator only needs the
/// annotation's analyzer element to read its constant arguments (zorphy#1025).
///
/// The URL names the DECLARING library (`src/json_key.dart`): a
/// `TypeChecker` matches the element's own library, not the barrel that
/// re-exports it.
const TypeChecker jsonKeyChecker = TypeChecker.fromUrl(
  'package:json_annotation/src/json_key.dart#JsonKey',
);

/// The repeatable `@ZorphyIndex` class annotation (issue #996).
///
/// It lives beside the runtime contract it doubles as, in
/// `zorphy_annotation/lib/src/zorphy_field.dart`, because Dart has one
/// namespace per library and the annotation and the generic runtime
/// `ZorphyIndex<T>` cannot be two classes with one exported name.
const TypeChecker zorphyIndexChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/zorphy_field.dart#ZorphyIndex',
);

/// The parsed annotation values of one archetype-annotated class.
final class ArchetypeDeclaration {
  /// The archetype annotation found on the class.
  final ZorphyArchetype archetype;

  /// `ZorphyEntity.principalKey` LOWERED to an ordered component list.
  ///
  /// `principalKey: #id` is `['id']`; `principalKey: [#sellerId, #sku]` keeps
  /// the declared order, which is the order every digest and key map walks
  /// (issue #843). Empty when the declaration names no key at all.
  final List<String> principalKeyFields;

  /// The SCALAR form of [principalKeyFields] — its single component, or `null`
  /// when the declaration names no key or a composite one.
  ///
  /// Callers that genuinely need one identity field keep their meaning; a
  /// caller that must work for a composite identity reads [principalKeyFields].
  String? get principalKey =>
      principalKeyFields.length == 1 ? principalKeyFields.single : null;

  /// `ZorphyEntity.schemaVersion` (default `1`).
  final int schemaVersion;

  /// Optional `Symbol` (`#migrateEntity`) naming the top-level/static upcaster
  /// function in the declaring library.
  final String? migrateWireName;

  /// When `true`, the class was declared with `@ZorphyUnion`.
  final bool isUnion;

  /// `discriminator` — the wire key, default `'kind'`.
  final String discriminator;

  /// `replaySafe` for a `@ZorphyIntent`, `null` for every other archetype.
  final bool? replaySafe;

  /// `ZorphyIntent.name` — the intent's DECLARED identity name (zorphy#844),
  /// `null` when the annotation sets none and for every other archetype. The
  /// class name is the default, applied by [HierarchyResolver].
  final String? name;

  /// `ZorphyIntent.identity` LOWERED to field names (zorphy#1273), in declared
  /// order. Empty when the declaration names no identity (or is not an intent).
  final List<String> identityFields;

  /// The explicit subtypes declared on the annotation (`List<Type>`), lowered
  /// to class elements. These are the subtypes the generator cannot infer from
  /// the same library — the cross-library escape hatch.
  final List<ClassElement> explicitSubTypes;

  /// The indexes declared with repeatable `@ZorphyIndex` annotations, in
  /// declaration order (issue #996).
  final List<ZorphyIndexIr> indexes;

  const ArchetypeDeclaration({
    required this.archetype,
    this.principalKeyFields = const [],
    required this.isUnion,
    required this.discriminator,
    required this.replaySafe,
    required this.explicitSubTypes,
    this.indexes = const [],
    this.name,
    this.identityFields = const [],
    this.schemaVersion = 1,
    this.migrateWireName,
  });

  /// The lowered archetype kind.
  ArchetypeKind get kind => archetype.kind;
}

/// Parsed archetype declarations for one library.
final class ArchetypeLibraryIr {
  const ArchetypeLibraryIr({required this.library, required this.declarations});

  final LibraryElement library;
  final List<(ClassElement, ArchetypeDeclaration)> declarations;
}
