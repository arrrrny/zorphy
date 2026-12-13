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

import 'part_directive_cleaner.dart';

part 'v3_codemod/codemod_ast.dart';
part 'v3_codemod/codemod_helpers.dart';
part 'v3_codemod/codemod_nullability.dart';
part 'v3_codemod/codemod_entity_scan.dart';
part 'v3_codemod/codemod_class_scan.dart';
part 'v3_codemod/codemod_codecs.dart';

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
  /// v3 emits a generated archetype as a `final` leaf or a `sealed` root /
  /// intermediate, so a v2-legal `class StreamedResponse extends Response` may
  /// no longer compile after migration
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
  static List<String> subtypeWarningsIn(
    String source,
    Set<String> generatedTypes,
  ) {
    final unit = _parse(source);
    if (unit == null) return const <String>[];
    final typedefs = _typedefsIn(unit);
    final warnings = <String>[];
    for (final declaration in unit.declarations) {
      final name = _typeNameOf(declaration);
      if (name == null) continue;
      if (_hasArchetypeAnnotation(declaration)) continue;
      for (final supertype in _resolvedSuperTypeNames(declaration, typedefs)) {
        if (!generatedTypes.contains(supertype)) continue;
        warnings.add(
          '$name is a subtype of generated archetype $supertype '
          '(v3 emits it as a final or sealed class)',
        );
      }
    }
    return warnings;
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

  /// The explicit `json_annotation` import a Zorphy file needs once
  /// `zorphy_annotation` stops re-exporting it in 3.9.0 (zorphy#1027).
  static const String jsonAnnotationImportUri =
      'package:json_annotation/json_annotation.dart';

  /// Rewrites `@JsonKey(...)` on the members of Zorphy archetypes to
  /// `@ZorphyField(...)` (zorphy#1069).
  ///
  /// Both the v2 spellings (`@Zorphy`, `@Zorphy2`, `@ZorphySealed`) and the v3
  /// archetypes count as a Zorphy model, so an already-migrated file is
  /// bridged too. `name:` becomes `wireName:` and `ignore:` is carried
  /// unchanged; every other `@JsonKey` option has no `@ZorphyField`
  /// counterpart, so it is dropped and named in a TODO comment above the
  /// annotation instead of being silently lost. The replacement is spelled
  /// with the archetype annotation's own import prefix (`@z.Zorphy2` yields
  /// `@z.ZorphyField`), since both annotations come from `zorphy_annotation`.
  static void _collectJsonKeys(
    CompilationUnit unit,
    String source,
    List<_Span> spans,
  ) {
    final todoLines = <String>{};
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      final archetype = _archetypeAnnotation(declaration);
      if (archetype == null) continue;
      final prefix = _annotationPrefix(archetype);
      for (final meta in _memberMetadata(declaration)) {
        if (_annotationName(meta) != 'JsonKey') continue;
        final kept = <String>[];
        final unsupported = <String>[];
        for (final argument
            in meta.arguments?.arguments ?? const <Argument>[]) {
          if (argument is NamedArgument) {
            final name = argument.name.lexeme;
            final text = argument.toSource();
            if (name == 'name') {
              kept.add('wireName${text.substring(name.length)}');
            } else if (name == 'ignore') {
              kept.add(text);
            } else {
              unsupported.add(name);
            }
          } else if (argument is Expression) {
            unsupported.add(argument.toSource());
          }
        }
        spans.add(
          _Span(
            meta.offset,
            meta.end,
            '@${prefix}ZorphyField(${kept.join(', ')})',
          ),
        );
        if (unsupported.isEmpty) continue;
        final lineStart = _lineStart(source, meta.offset);
        final todo =
            '${_indentOf(source, lineStart)}'
            '// TODO(zorphy-migrate): @JsonKey option(s) not supported by '
            '@ZorphyField: ${unsupported.join(', ')}';
        if (todoLines.add('$lineStart:$todo')) {
          spans.add(_Span(lineStart, lineStart, '$todo\n'));
        }
      }
    }
  }

  /// Metadata attached to [declaration]'s members, constructor parameters
  /// included (`$User({@JsonKey(name: 'x') this.x})`).
  static Iterable<Annotation> _memberMetadata(
    ClassDeclaration declaration,
  ) sync* {
    for (final member in declaration.body.members) {
      yield* member.metadata;
      if (member is ConstructorDeclaration) {
        for (final parameter in member.parameters.parameters) {
          yield* parameter.metadata;
        }
      }
    }
  }

  /// The first zorphy archetype annotation on [declaration], v2 or v3.
  static Annotation? _archetypeAnnotation(AnnotatedNode declaration) {
    for (final meta in declaration.metadata) {
      if (archetypeAnnotations.contains(_annotationName(meta))) return meta;
    }
    return null;
  }

  /// The import prefix of [meta]'s annotation (`z.` for `@z.Zorphy2`), or ''.
  static String _annotationPrefix(Annotation meta) {
    final name = meta.name.name;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(0, dot + 1);
  }

  /// Adds the explicit `json_annotation` import to a Zorphy file that still
  /// carries a `@JsonKey` after the archetype rewrite (zorphy#1069), and
  /// removes it once the bridge consumed every `@JsonKey` and nothing else
  /// from `json_annotation` is referenced.
  ///
  /// A file without a Zorphy archetype is returned untouched: the codemod
  /// only owns Zorphy libraries, and an unrelated json_serializable file must
  /// stay byte-for-byte unchanged.
  static String _ensureJsonAnnotationImport(String source) {
    // Cheap pre-check: without a `JsonKey` and without the import in the text
    // neither the import nor its removal can be owed, so the file is not
    // parsed a second time.
    if (!source.contains('JsonKey') &&
        !source.contains(jsonAnnotationImportUri)) {
      return source;
    }
    final unit = _parse(source);
    if (unit == null) return source;
    PartOfDirective? partOf;
    for (final directive in unit.directives) {
      if (directive is PartOfDirective) partOf = directive;
    }
    if (partOf != null) {
      // A part file shares its library's imports and cannot declare its own:
      // the import belongs to the library, which this per-file transform
      // cannot see, so the part only gets a TODO naming what its library
      // needs.
      if (!_carriesJsonKey(unit)) return source;
      return _insertPartImportTodo(source, partOf);
    }
    if (!_carriesArchetype(unit)) return source;
    final import = _jsonAnnotationImport(unit);
    if (_carriesJsonKey(unit)) {
      if (import != null) return source;
      final offset = _importInsertionOffset(source, unit);
      final needsBreak = offset > 0 && source.codeUnitAt(offset - 1) != 0x0a;
      final text =
          "${needsBreak ? '\n' : ''}import '$jsonAnnotationImportUri';\n";
      return source.replaceRange(offset, offset, text);
    }
    // Every `@JsonKey` was bridged. The import is dead unless another
    // `json_annotation` symbol (or a prefixed reference) still needs it.
    if (import == null || import.prefix != null) return source;
    if (_referencesJsonAnnotationSymbol(unit)) return source;
    return _removeImport(source, import);
  }

  /// The `package:json_annotation` import of [unit], or null when absent.
  static ImportDirective? _jsonAnnotationImport(CompilationUnit unit) {
    for (final directive in unit.directives) {
      if (directive is ImportDirective &&
          directive.uri.stringValue == jsonAnnotationImportUri) {
        return directive;
      }
    }
    return null;
  }

  /// Leaves a TODO in a part file that still carries a `@JsonKey`: the part
  /// cannot declare the import its library needs (zorphy#1069).
  static String _insertPartImportTodo(
    String source,
    PartOfDirective directive,
  ) {
    final lineEnd = source.indexOf('\n', directive.end);
    final offset = lineEnd < 0 ? source.length : lineEnd + 1;
    final todo =
        '// TODO(zorphy-migrate): add import '
        "'$jsonAnnotationImportUri'; to the library that owns this part "
        '(zorphy#1069).';
    return source.replaceRange(
      offset,
      offset,
      '${lineEnd < 0 ? '\n' : ''}$todo\n',
    );
  }

  /// Removes [directive]'s whole line from [source].
  static String _removeImport(String source, ImportDirective directive) {
    final start = _lineStart(source, directive.offset);
    final lineEnd = source.indexOf('\n', directive.end);
    final end = lineEnd < 0 ? source.length : lineEnd + 1;
    return source.replaceRange(start, end, '');
  }

  /// The public names `package:json_annotation` exposes (4.12.0), so an import
  /// is only dropped when no other of its symbols is referenced.
  static const Set<String> _jsonAnnotationSymbols = {
    'JsonKey',
    'JsonSerializable',
    'JsonValue',
    'JsonEnum',
    'JsonConverter',
    'JsonLiteral',
    'FieldRename',
    'CheckedFromJsonException',
    'BadKeyException',
    'DisallowedNullValueException',
    'MissingRequiredKeysException',
    'UnrecognizedKeysException',
    r'$checkKeys',
    r'$checkedConvert',
    r'$checkedCreate',
    r'$checkedNew',
    r'$enumDecode',
    r'$enumDecodeNullable',
  };

  /// Whether [unit] still references a symbol `json_annotation` provides.
  static bool _referencesJsonAnnotationSymbol(CompilationUnit unit) {
    final visitor = _JsonAnnotationSymbolVisitor();
    unit.visitChildren(visitor);
    return visitor.found;
  }

  /// Whether [unit] declares a class carrying a zorphy archetype annotation.
  static bool _carriesArchetype(CompilationUnit unit) {
    for (final declaration in unit.declarations) {
      if (_hasArchetypeAnnotation(declaration)) return true;
    }
    return false;
  }

  /// Whether any `@JsonKey` annotation is left anywhere in [unit].
  static bool _carriesJsonKey(CompilationUnit unit) {
    final visitor = _JsonKeyVisitor();
    unit.visitChildren(visitor);
    return visitor.found;
  }

  /// Offset at which the `json_annotation` import keeps the file's directive
  /// order: `dart:` imports, then `package:` imports alphabetically, then
  /// relative ones.
  static int _importInsertionOffset(String source, CompilationUnit unit) {
    final imports = <ImportDirective>[];
    LibraryDirective? library;
    for (final directive in unit.directives) {
      if (directive is ImportDirective) imports.add(directive);
      if (directive is LibraryDirective) library = directive;
    }
    for (final directive in imports) {
      if (_importSortsAfter(
        directive.uri.stringValue ?? '',
        jsonAnnotationImportUri,
      )) {
        return _lineStart(source, directive.offset);
      }
    }
    final anchor = imports.isNotEmpty ? imports.last.end : library?.end;
    if (anchor == null) return _headerEndOffset(source);
    final newline = source.indexOf('\n', anchor);
    return newline < 0 ? source.length : newline + 1;
  }

  /// Offset just past the leading `//` header comment block, so an import
  /// inserted into a directive-less file stays below its header comment.
  static int _headerEndOffset(String source) {
    final header = RegExp(r'^(?:[ \t]*//[^\n]*\n)*').firstMatch(source);
    return header?.end ?? 0;
  }

  /// Whether [uri] sorts after [target] in Dart's directive order.
  static bool _importSortsAfter(String uri, String target) {
    int rank(String value) {
      if (value.startsWith('dart:')) return 0;
      if (value.startsWith('package:')) return 1;
      return 2;
    }

    final rank0 = rank(uri);
    final rank1 = rank(target);
    if (rank0 != rank1) return rank0 > rank1;
    return uri.compareTo(target) > 0;
  }
}
