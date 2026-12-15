/// v2 -> v3 AST migration codemod (ISSUE-019, arrrrny/zorphy#194).
///
/// Rewrites a v2 `@Zorphy` / `@Zorphy2` / `@ZorphySealed` codebase onto the
/// zero-preset v3 archetypes:
///
///  - every v2 `preset:` and `generate*` boolean argument is dropped;
///  - `@Zorphy` / `@Zorphy2` on an `id`-bearing class becomes
///    `@ZorphyEntity(principalKey: #id)`, on an `id`-less class `@ZorphyValue()`
///    (or `@ZorphyUnion()` when it is a v2 union base carrying
///    `explicitSubTypes:`);
///  - `@ZorphySealed` becomes `@ZorphyUnion`;
///  - `.fromJson(map)` becomes `.fromWire(map)` with a `// TODO(trust-boundary)`
///    marker, and `.toJson()` becomes `.toWire()`. A `fromWire` result that is
///    consumed as a value gains `.getOrThrow()`; a typed-instance `fromJson`
///    receiver is rewritten to the static `Type.fromWire(map)` call, because
///    the generated member is static (#235, #238).
///
/// Codec rewrites are scoped to zorphy types: a call is migrated only when its
/// receiver is the generated type of a v2-annotated declaration (a `$User`
/// declaration generates the concrete type `User`) or a variable, parameter or
/// field declared with such a type. Type names are discovered in the file being
/// transformed and, when the codemod is driven over a whole tree (as the CLI
/// does), supplied up front via [V3Codemod.knownTypes] so calls in files that
/// do not carry the annotation are still recognised. Unrelated serializers —
/// `json_serializable`, `dart_mappable`, hand-written `fromJson`/`toJson`
/// helpers — are left untouched. A receiver whose zorphy type lives outside
/// the tree being migrated is not detectable and is deliberately left alone.
///
/// The transform is span-based over the analyzer's parse tree (the same
/// approach `zorphy_migrator` uses): only the matched annotation / method-name
/// spans are replaced, so file order, comments and unrelated code survive
/// untouched. The stale v2 part directives go with it (#249, #538):
/// `PartDirectiveCleaner` KEEPS the library's own `part '*.zorphy.dart';`
/// directive (v3 requires it — the builder writes a `part of`-headed file but
/// does not add the directive itself), drops only a directive pointing at a
/// stale differently-named file, and decides `.g.dart` ownership from the AST
/// (Trap 11, #1019): a pure-Zorphy file's `.g.dart` is rewritten to
/// `.zorphy.dart`, a file that also declares another codegen annotation
/// (`@JsonSerializable`, `@riverpod`, `@freezed`, `@RealmModel`) keeps its
/// `.g.dart` and gains `.zorphy.dart` beside it, and a file with no Zorphy
/// archetype keeps every `.g.dart` untouched. It reports the removed (stale)
/// URIs so the CLI can delete the stale `.zorphy.dart` files under `--apply`.
/// A file with no v2 construct and no stale part is returned byte-for-byte
/// unchanged.
library;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:path/path.dart' as p;

import 'part_directive_cleaner.dart';

part 'v3_codemod/codemod_ast.dart';
part 'v3_codemod/codemod_helpers.dart';
part 'v3_codemod/codemod_nullability.dart';
part 'v3_codemod/codemod_entity_scan.dart';
part 'v3_codemod/codemod_class_scan.dart';
part 'v3_codemod/codemod_codecs.dart';
part 'v3_codemod/codemod_json_key.dart';

/// One same-file `typedef Name<Params> = Body;` alias.
///
/// [parameters] are the alias's own type-parameter names, so a use site's
/// type arguments can be substituted into [body] before nullability is
/// decided (`typedef Nullable<T> = T?;` used as `Nullable<String> id`).
class V3Codemod {
  /// Zorphy type names discovered in OTHER files of the tree being migrated.
  ///
  /// The CLI collects these in a first pass so a codec call in a file that
  /// does not declare the annotated class can still be scoped correctly.
  /// Empty by default — types declared in the file itself are always found.
  final Set<String> knownTypes;

  /// Names of classes that declare an `id` field/getter directly, discovered
  /// across the WHOLE tree in the CLI's first pass.
  ///
  /// A class that inherits `id` from a parent in another file is an entity
  /// too; without this cross-file root set the child would be misclassified as
  /// `@ZorphyValue()` while its parent becomes `@ZorphyEntity(...)` — the
  /// invalid mixed-archetype hierarchy of #235 Case 2. Empty by default, in
  /// which case only same-file inheritance is walked.
  ///
  /// Names are BARE identifiers matched tree-wide: a package where two files
  /// declare the same class name needs manual review, since an unrelated
  /// `Base` carrying `id` could otherwise classify a local `Base`-derived
  /// child as an entity. A parent declared in the file being transformed
  /// always wins over this global set (see [_hasId]).
  final Set<String> knownEntityRoots;

  /// Direct supertype names per class, keyed by class name, collected across
  /// the WHOLE tree in the CLI's first pass.
  ///
  /// With [knownEntityRoots] alone, classification stops at the first parent
  /// that does not itself declare `id`: `Leaf implements Middle` where
  /// `Middle implements Root` and only `Root` declares `id` leaves `Leaf` a
  /// value. These edges let [V3Codemod] walk that chain transitively (#238).
  /// Bare names are matched tree-wide, with the same collision caveat as
  /// [knownEntityRoots]. Empty by default — only same-file declarations are
  /// walked then.
  final Map<String, List<String>> inheritanceEdges;

  /// Every zorphy archetype annotation: the v2 spellings the codemod rewrites
  /// and the v3 spellings an already-migrated tree carries. Shared with the
  /// part-directive cleaner so the two definitions cannot drift
  /// (arrrrny/zorphy#1031).
  static const Set<String> archetypeAnnotations = zorphyArchetypeAnnotations;

  const V3Codemod({
    this.knownTypes = const <String>{},
    this.knownEntityRoots = const <String>{},
    this.inheritanceEdges = const <String, List<String>>{},
  });

  /// The trust-boundary marker inserted beside every rewritten `fromWire`.
  static const String trustBoundaryTodo =
      '// TODO(trust-boundary): handle BoundaryErr';

  /// Bounds alias expansion: valid Dart rejects cyclic typedefs, so a cycle
  /// here is malformed input that must not hang (zorphy #968).
  static const int maxAliasDepth = 32;

  /// The zorphy-generated type names declared in [source].
  ///
  /// A v2 annotation on `$Foo` generates the concrete type `Foo`. Used by the
  /// CLI's first pass to scope codec rewrites across a whole tree; an
  /// unparseable file contributes no types.
  static Set<String> zorphyTypesIn(String source) {
    final unit = _parse(source);
    return unit == null ? <String>{} : _zorphyTypes(unit);
  }

  /// Names of classes in [source] that declare an `id` field/getter DIRECTLY.
  ///
  /// The CLI unions these across the whole tree into
  /// [V3Codemod.knownEntityRoots] so a class that inherits `id` from a parent
  /// in another file is still classified as an entity (#235 Case 2). An
  /// unparseable file contributes no roots.
  static Set<String> entityRootsIn(String source) {
    final unit = _parse(source);
    if (unit == null) return <String>{};
    final typedefs = _typedefsIn(unit);
    final roots = <String>{};
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      if (_declaresId(declaration, typedefs)) {
        roots.add(declaration.namePart.typeName.lexeme);
      }
    }
    return roots;
  }

  /// Direct superclass / mixin / interface names for each class in [source].
  ///
  /// The CLI unions these across the whole tree into
  /// [V3Codemod.inheritanceEdges] so a class inheriting `id` through a parent
  /// in another file is still classified as an entity (#238). An unparseable
  /// file contributes no edges.
  static Map<String, List<String>> inheritanceEdgesIn(String source) {
    final unit = _parse(source);
    if (unit == null) return <String, List<String>>{};
    final edges = <String, List<String>>{};
    for (final declaration in unit.declarations) {
      if (declaration is ClassDeclaration) {
        edges[declaration.namePart.typeName.lexeme] = _superTypeNames(
          declaration,
        );
      }
    }
    return edges;
  }

  /// The zorphy-generated type names declared in [source], for subtype
  /// detection: a v2 annotation (`$Response` -> `Response`) AND a v3
  /// archetype (`@ZorphyValue()` on `$Response` -> `Response`), so a tree
  /// that was already migrated is still covered (zorphy #1014).
  ///
  /// Bare names only: the caller unions the sets tree-wide, so an unrelated
  /// same-named class in another library is not distinguished here.
  /// `MigrateV3Runner` scopes the union with [archetypeFactsIn] before it
  /// warns; [inheritanceEdgesIn] carries the same bare-name caveat.
  ///
  /// An unparseable file contributes no types.
  static Set<String> generatedArchetypeTypesIn(String source) {
    final unit = _parse(source);
    if (unit == null) return <String>{};
    final types = <String>{};
    for (final declaration in unit.declarations) {
      final name = _typeNameOf(declaration);
      if (name == null) continue;
      if (!_hasArchetypeAnnotation(declaration)) continue;
      types.add(_generatedName(name));
    }
    return types;
  }

  /// The tree-wide facts of [source] that subtype-warning scoping needs.
  ///
  /// An unparseable file contributes empty facts.
  static ArchetypeFacts archetypeFactsIn(String source) {
    final unit = _parse(source);
    if (unit == null) return const ArchetypeFacts();
    final typedefs = _typedefsIn(unit);
    final generated = <String>{};
    final intents = <String>{};
    final declared = <String>{};
    final annotatedSupers = <String>{};
    for (final declaration in unit.declarations) {
      final name = _typeNameOf(declaration);
      if (name == null) continue;
      declared.add(name);
      if (!_hasArchetypeAnnotation(declaration)) continue;
      final generatedName = _generatedName(name);
      generated.add(generatedName);
      declared.add(generatedName);
      if (_hasAnnotation(declaration, 'ZorphyIntent')) {
        intents.add(generatedName);
      }
      annotatedSupers.addAll(
        _resolvedSuperTypeNames(declaration, typedefs).map(_generatedName),
      );
    }
    return ArchetypeFacts(
      generatedTypes: generated,
      intentTypes: intents,
      declaredTypes: declared,
      annotatedSuperTypes: annotatedSupers,
      importedUris: _importedUris(unit),
      partUris: _partUris(unit),
    );
  }

  /// Warnings for every type in [source] that subtypes one of
  /// [generatedTypes] without carrying an archetype of its own.
  ///
  /// The string form of [subtypeDiagnosticsIn], kept for callers that only
  /// print: same messages, same order.
  static List<String> subtypeWarningsIn(
    String source,
    Set<String> generatedTypes,
  ) => [
    for (final diagnostic in subtypeDiagnosticsIn(source, generatedTypes))
      diagnostic.message,
  ];

  /// Structured findings for every type in [source] that subtypes one of
  /// [generatedTypes] without carrying an archetype of its own.
  ///
  /// v3 emits a generated archetype as a `final` leaf or a `sealed` root /
  /// intermediate, so a v2-legal `class StreamedResponse extends Response`
  /// may no longer compile after migration
  /// (`subtype_of_base_or_final_is_not_base_final_or_sealed`). The migration
  /// cannot rewrite the subtype safely, so it must at least name it instead of
  /// leaving a silent compile error (zorphy #1014).
  ///
  /// A subtype that carries an archetype annotation is a zorphy hierarchy
  /// member (the v3 generator links annotated hierarchies), not a warning.
  /// Class type aliases, enums and mixins are inspected as well as classes,
  /// and a supertype written through a typedef alias is resolved to its
  /// target. [generatedTypes] is the caller's scoped set (see
  /// [archetypeFactsIn]).
  static List<SubtypeDiagnostic> subtypeDiagnosticsIn(
    String source,
    Set<String> generatedTypes,
  ) {
    final unit = _parse(source);
    if (unit == null) return const <SubtypeDiagnostic>[];
    final typedefs = _typedefsIn(unit);
    final diagnostics = <SubtypeDiagnostic>[];
    for (final declaration in unit.declarations) {
      final name = _typeNameOf(declaration);
      if (name == null) continue;
      if (_hasArchetypeAnnotation(declaration)) continue;
      for (final supertype in _resolvedSuperTypeNames(declaration, typedefs)) {
        if (!generatedTypes.contains(supertype)) continue;
        final location = _lineColumnOf(source, declaration.offset);
        diagnostics.add(
          SubtypeDiagnostic(
            typeName: name,
            supertype: supertype,
            offset: declaration.offset,
            line: location.line,
            column: location.column,
          ),
        );
      }
    }
    return diagnostics;
  }

  /// Returns [source] with every v2 construct migrated to v3 and the stale
  /// v2 part directives stripped (#249).
  ///
  /// [fileName] is the library file's own name (`user.dart`); it names the
  /// clean `part '<name>.zorphy.dart';` (and the `part '<name>.g.dart';` kept
  /// beside it when another codegen annotation owns that output) restored for
  /// a Zorphy file whose directives were rewritten (Trap 11, #1019).
  String transform(String source, {String? fileName}) {
    final unit = _parse(source);
    if (unit == null) return source;

    final types = <String>{...knownTypes, ..._zorphyTypes(unit)};
    final classes = _classesIn(unit);
    final typedefs = _typedefsIn(unit);
    final variables = _zorphyVariables(unit, types);

    final spans = <_Span>[];
    _collectAnnotations(
      unit,
      classes,
      typedefs,
      knownTypes,
      knownEntityRoots,
      inheritanceEdges,
      spans,
    );
    _collectCodecs(unit, source, types, variables, spans);
    _collectJsonKeys(unit, source, spans);

    // Spans apply to the ORIGINAL source; the cleaner then re-parses the
    // rewritten text, so its directive offsets stay valid. It decides
    // `.g.dart` ownership from the migrated AST (Trap 11): an unrelated
    // json_serializable file passes through untouched.
    final migrated = spans.isEmpty ? source : _apply(source, spans);
    final bridged = _ensureJsonAnnotationImport(migrated);
    final cleaned = PartDirectiveCleaner.clean(
      PartDirectiveCleanArg(source: bridged, libraryFileName: fileName),
    );
    return cleaned.source;
  }

  /// Moves the `json_annotation` import a migrated PART needs into the
  /// library that owns it, when that library is among [sources].
  ///
  /// A part file shares its library's imports and cannot declare its own, so
  /// [transform] can only leave a TODO there (zorphy#1069). When the whole
  /// tree is available (as in the `migrate_v3` runner) the owning library is
  /// resolvable: the import is inserted there and the TODO is removed from
  /// the part. A `part of package:...` / `part of <name>` part, one whose
  /// library is outside [sources], one whose library does not parse, and a
  /// nested part whose owning file is itself a `part of` keep the TODO — that
  /// is the documented boundary.
  ///
  /// Idempotent: an already-imported library is left alone, and a part with
  /// no TODO is returned unchanged.
  static Map<String, String> resolvePartImports(Map<String, String> sources) {
    final result = Map<String, String>.from(sources);
    final librariesNeedingImport = <String>{};
    for (final entry in sources.entries) {
      final unit = _parse(entry.value);
      if (unit == null) continue;
      PartOfDirective? partOf;
      for (final directive in unit.directives) {
        if (directive is PartOfDirective) partOf = directive;
      }
      if (partOf == null) continue;
      if (!_carriesJsonKey(unit)) continue;
      final uri = partOf.uri?.stringValue;
      // A named or `package:` part does not resolve to a file of this tree.
      if (uri == null || uri.contains(':')) continue;
      final library = p.normalize(p.join(p.dirname(entry.key), uri));
      if (!sources.containsKey(library)) continue;
      final libraryUnit = _parse(result[library]!);
      // Keep the part's TODO unless the owning file is a library that can
      // take the import: an unparseable library silently skips the insertion
      // below, and a nested part (`a.dart` -> `b.dart` -> `c.dart`) is itself
      // a `part of` and cannot declare imports.
      if (libraryUnit == null) continue;
      if (_jsonAnnotationImport(libraryUnit) == null &&
          libraryUnit.directives.any((d) => d is PartOfDirective)) {
        continue;
      }
      librariesNeedingImport.add(library);
      result[entry.key] = _removePartImportTodo(entry.value);
    }
    for (final library in librariesNeedingImport) {
      final unit = _parse(result[library]!);
      if (unit == null || _jsonAnnotationImport(unit) != null) continue;
      result[library] = _insertJsonAnnotationImport(result[library]!, unit);
    }
    return result;
  }

  /// The explicit `json_annotation` import a Zorphy file needs once
  /// `zorphy_annotation` stops re-exporting it in 3.9.0 (zorphy#1027).
  static const String jsonAnnotationImportUri =
      'package:json_annotation/json_annotation.dart';
}

/// 1-based [line] and [column] of [offset] in [source].
({int line, int column}) _lineColumnOf(String source, int offset) {
  var line = 1;
  var column = 1;
  final end = offset < source.length ? offset : source.length;
  for (var i = 0; i < end; i++) {
    if (source.codeUnitAt(i) == 0x0a) {
      line++;
      column = 1;
    } else {
      column++;
    }
  }
  return (line: line, column: column);
}

/// One type that subtypes a generated archetype without an archetype of its
/// own (zorphy #1014).
///
/// The codemod does not rewrite it: whether the subtype should become a
/// hierarchy member (its own archetype annotation) or stop extending the
/// archetype is a design decision only the author can make. The diagnostic
/// carries everything needed to make it: the location, the message and the
/// two safe remediations.
class SubtypeDiagnostic {
  /// The subtype's declared name.
  final String typeName;

  /// The generated archetype it subtypes.
  final String supertype;

  /// Character offset of the declaration in its source.
  final int offset;

  /// 1-based line of the declaration.
  final int line;

  /// 1-based column of the declaration.
  final int column;

  const SubtypeDiagnostic({
    required this.typeName,
    required this.supertype,
    required this.offset,
    required this.line,
    required this.column,
  });

  /// The one-line description of the compile error this will become.
  String get message =>
      '$typeName is a subtype of generated archetype $supertype '
      '(v3 emits it as a final or sealed class)';

  /// The safe fixes, neither of which the codemod can choose for the author.
  String get remediation =>
      'annotate $typeName with its own zorphy archetype to join the '
      'hierarchy, or stop extending $supertype';

  @override
  String toString() => '$message at $line:$column ($remediation)';
}
