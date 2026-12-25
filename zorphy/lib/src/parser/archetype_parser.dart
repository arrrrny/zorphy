/// Reads the v3 archetype annotations of one class element.
///
/// This is the only place the parser touches `ConstantReader`: every value is
/// read with `peek()` so an unset argument stays `null` instead of throwing,
/// exactly like `AnnotationParser` does for the legacy annotations.
///
/// A class carries at most ONE archetype annotation; when it carries more,
/// the first match in [ZorphyArchetype.all] wins.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:logging/logging.dart';
import 'package:source_gen/source_gen.dart';

import 'declared_type_text.dart';
import 'polymorphic_ir.dart';

part 'archetype_parser_resolution.dart';

/// Non-fatal parser diagnostics (a dropped unnamed redirecting factory).
///
/// Routed through `package:logging` instead of `print` so a build integration
/// or a test can listen on [Logger.root] and assert them (#1269).
final Logger _log = Logger('zorphy.parser');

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

/// Reads archetype declarations off class elements.
final class ArchetypeParser {
  const ArchetypeParser._();

  /// Parses [element]'s archetype annotation, or `null` when the class
  /// carries none of the five v3 annotations.
  static ArchetypeDeclaration? parse(ClassElement element) {
    for (final archetype in ZorphyArchetype.all) {
      final annotation = archetype.checker.firstAnnotationOf(element);
      if (annotation == null) continue;
      return _read(element, annotation, archetype);
    }
    return null;
  }

  /// Annotated classes paired with their parsed declarations.
  static List<(ClassElement, ArchetypeDeclaration)> annotatedDeclarations(
    LibraryElement library,
  ) {
    final annotated = <(ClassElement, ArchetypeDeclaration)>[];
    for (final element in library.classes) {
      final declaration = parse(element);
      if (declaration != null) annotated.add((element, declaration));
    }
    return annotated;
  }

  /// Parses one library into the immutable declaration bundle shared by roots.
  static ArchetypeLibraryIr parseLibrary(LibraryElement library) {
    return ArchetypeLibraryIr(
      library: library,
      declarations: List.unmodifiable(annotatedDeclarations(library)),
    );
  }

  static ArchetypeDeclaration _read(
    ClassElement element,
    DartObject annotation,
    ZorphyArchetype archetype,
  ) {
    final reader = ConstantReader(annotation);
    final principalKeyFields = _readSymbolFields(reader.peek('principalKey'));

    final migrateSymbol = reader.peek('migrateWireName');
    final migrateWireName = migrateSymbol == null || migrateSymbol.isNull
        ? null
        : migrateSymbol.objectValue.toSymbolValue();

    return ArchetypeDeclaration(
      archetype: archetype,
      principalKeyFields: principalKeyFields,
      isUnion: identical(archetype, ZorphyArchetype.union),
      discriminator: reader.peek('discriminator')?.stringValue ?? 'kind',
      replaySafe: reader.peek('replaySafe')?.boolValue,
      name: reader.peek('name')?.stringValue,
      identityFields: _readSymbolFields(reader.peek('identity')),
      explicitSubTypes: _readExplicitSubTypes(reader),
      indexes: _readIndexes(element),
      schemaVersion: reader.peek('schemaVersion')?.intValue ?? 1,
      migrateWireName: migrateWireName,
    );
  }

  /// Reads a `Symbol`/`List<Symbol>` annotation argument in BOTH legal shapes
  /// into an ordered name list: `#id` is `['id']`, `[#sellerId, #sku]` keeps the
  /// declared order (issue #843, reused by `identity` in #1273).
  ///
  /// `null`, an absent value and an explicitly `null` key all lower to the
  /// empty list. A non-symbol entry is dropped rather than stringified, so
  /// `[#a, 123]` reads as `['a']`; when no valid component remains the empty
  /// list fails the resolver's E001 exactly like an undeclared key.
  static List<String> _readSymbolFields(ConstantReader? reader) {
    if (reader == null || reader.isNull) return const [];
    final value = reader.objectValue;
    final entries = value.toListValue();
    if (entries != null) {
      return List.unmodifiable([
        for (final entry in entries)
          if (!entry.isNull && (entry.type?.isDartCoreSymbol ?? false))
            entry.toSymbolValue(),
      ]);
    }
    if (!(value.type?.isDartCoreSymbol ?? false)) return const [];
    return List.unmodifiable([value.toSymbolValue()]);
  }

  /// Reads every repeatable `@ZorphyIndex` on [element], in declaration
  /// order, into the IR the resolver carries (issue #996).
  ///
  /// Unlike `principalKey`, a malformed component is NOT silently dropped: the
  /// valid components are kept and the index is flagged [ZorphyIndexIr.malformed]
  /// so the resolver reports it as ZORPHY_E007, and an index with no valid
  /// component is kept (with an empty list) for the same reason.
  static List<ZorphyIndexIr> _readIndexes(ClassElement element) {
    final indexes = <ZorphyIndexIr>[];
    for (final annotation in zorphyIndexChecker.annotationsOf(element)) {
      final reader = ConstantReader(annotation);
      final declaredName = reader.peek('name')?.stringValue;
      final declaredPaths = reader
          .peek('nestedPaths')
          ?.objectValue
          .toListValue();
      final (fields, malformed) = declaredPaths != null
          ? _readIndexPathComponents(declaredPaths)
          : _readIndexComponents(reader.peek('declared'));
      indexes.add(
        ZorphyIndexIr(
          name: declaredName == null || declaredName.isEmpty
              ? null
              : declaredName,
          fields: fields,
          unique: reader.peek('unique')?.boolValue ?? false,
          malformed: malformed,
        ),
      );
    }
    return List<ZorphyIndexIr>.unmodifiable(indexes);
  }

  /// Reads the `List<String> paths` of `@ZorphyIndex.path([...])` (issue #1275).
  ///
  /// A path is a dot-separated getter chain (`'current.observedAtMillis'`).
  /// A non-string entry or an empty segment flags the index malformed so the
  /// resolver reports ZORPHY_E007 instead of narrowing it silently.
  static (List<String>, bool) _readIndexPathComponents(List<DartObject> paths) {
    final fields = <String>[];
    var malformed = false;
    for (final entry in paths) {
      final path = entry.type?.isDartCoreString ?? false
          ? ConstantReader(entry).stringValue
          : null;
      if (path == null ||
          path.isEmpty ||
          path.split('.').any((s) => s.isEmpty)) {
        malformed = true;
        continue;
      }
      fields.add(path);
    }
    return (List.unmodifiable(fields), malformed);
  }

  /// Reads a `@ZorphyIndex` component value in BOTH legal shapes — a `Symbol`
  /// (`#price`) and an ordered `List<Symbol>` (`[#sellerId, #sku]`) — and
  /// reports whether any entry was NOT a symbol.
  ///
  /// [ZorphyIndex.componentSymbols] rejects the malformed shape at runtime;
  /// the generator's constant reader cannot throw, so it keeps the valid
  /// entries and lets the resolver diagnose the invalid ones instead of
  /// narrowing the index silently.
  static (List<String>, bool) _readIndexComponents(ConstantReader? reader) {
    if (reader == null || reader.isNull) return (const [], false);
    final value = reader.objectValue;
    bool isSymbol(DartObject entry) =>
        !entry.isNull && (entry.type?.isDartCoreSymbol ?? false);
    final entries = value.toListValue();
    if (entries != null) {
      final fields = <String>[];
      var malformed = false;
      for (final entry in entries) {
        final symbol = entry.toSymbolValue();
        if (isSymbol(entry) && symbol != null) {
          fields.add(symbol);
        } else {
          malformed = true;
        }
      }
      return (List.unmodifiable(fields), malformed);
    }
    if (!isSymbol(value)) return (const [], true);
    return (List.unmodifiable([value.toSymbolValue()!]), false);
  }

  /// Reads the `explicitSubTypes` (`List<Type>`) of an annotation into class
  /// elements, or an empty list when unset. Each entry must name a class.
  static List<ClassElement> _readExplicitSubTypes(ConstantReader reader) {
    final list = reader.peek('explicitSubTypes');
    if (list == null || list.isNull) return const <ClassElement>[];
    final types = <ClassElement>[];
    for (final value in list.listValue) {
      final type = value.toTypeValue();
      final element = type?.element;
      if (element is ClassElement) types.add(element);
    }
    return types;
  }

  // The resolution half (union variants / user members / member bodies) lives
  // in `archetype_parser_resolution.dart` as `ArchetypeResolution`; these
  // delegates keep every public static entry point on `ArchetypeParser` so the
  // parser API is byte-for-byte identical (issue #1344).
  static List<ClassElement> unionVariants(ClassElement element) =>
      ArchetypeResolution.unionVariants(element);

  static List<ZorphyVariantFactoryIr> unionVariantFactories(
    ClassElement element,
  ) => ArchetypeResolution.unionVariantFactories(element);

  static Set<String> unionVariantsWithoutFromTrusted(
    Iterable<ClassElement> variants,
  ) => ArchetypeResolution.unionVariantsWithoutFromTrusted(variants);

  static List<ZorphyUserMemberIr> unionUserMembers(
    ClassElement element,
    Map<String, ZorphyMemberBody> bodyByName,
  ) => ArchetypeResolution.unionUserMembers(element, bodyByName);

  static ZorphyUserParamIr userParam(FormalParameterFragment fragment) =>
      ArchetypeResolution.userParam(fragment);

  static Map<String, ZorphyMemberBody> classMemberBodies(
    ClassElement element,
  ) => ArchetypeResolution.classMemberBodies(element);
}
