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
part 'v3_codemod/codemod_scans.dart';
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

  // The scans below are pure functions over source text; their bodies live in
  // `v3_codemod/codemod_scans.dart` (#1026). The signatures are the API.

  static Set<String> zorphyTypesIn(String source) => _zorphyTypesIn(source);
  static Set<String> entityRootsIn(String source) => _entityRootsIn(source);
  static Map<String, List<String>> inheritanceEdgesIn(String source) =>
      _inheritanceEdgesIn(source);
  static Set<String> generatedArchetypeTypesIn(String source) =>
      _generatedArchetypeTypesIn(source);
  static ArchetypeFacts archetypeFactsIn(String source) =>
      _archetypeFactsIn(source);
  static List<String> subtypeWarningsIn(
    String source,
    Set<String> generatedTypes,
  ) => _subtypeWarningsIn(source, generatedTypes);
  static List<SubtypeDiagnostic> subtypeDiagnosticsIn(
    String source,
    Set<String> generatedTypes,
  ) => _subtypeDiagnosticsIn(source, generatedTypes);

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
