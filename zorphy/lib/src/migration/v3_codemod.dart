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
/// `@JsonKey(...)` on a member of a Zorphy archetype is bridged to the
/// first-party `@ZorphyField(...)` (zorphy#1069): `name:` becomes `wireName:`,
/// `ignore:` is carried, and an option `@ZorphyField` does not have is dropped
/// with a `// TODO(zorphy-migrate):` comment naming it. When a non-Zorphy
/// declaration in the same Zorphy file still carries `@JsonKey`, the explicit
/// `package:json_annotation` import is added, because `zorphy_annotation`
/// stops re-exporting it in 3.9.0 (zorphy#1027); when the bridge consumed every
/// `@JsonKey` and nothing else from `json_annotation` is referenced, the now
/// unused import is removed. A part file cannot declare imports, so a surviving
/// `@JsonKey` there leaves a TODO naming the import its library needs.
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

/// One same-file `typedef Name<Params> = Body;` alias.
///
/// [parameters] are the alias's own type-parameter names, so a use site's
/// type arguments can be substituted into [body] before nullability is
/// decided (`typedef Nullable<T> = T?;` used as `Nullable<String> id`).
class _TypedefAlias {
  final List<String> parameters;
  final TypeAnnotation body;

  const _TypedefAlias(this.parameters, this.body);
}

/// One source-span replacement (`[start, end)` -> [text]).
class _Span {
  final int start;
  final int end;
  final String text;

  const _Span(this.start, this.end, this.text);
}

/// What one file contributes to the tree-wide subtype-warning scan.
///
/// [V3Codemod.archetypeFactsIn] returns it and `MigrateV3Runner` unions the
/// facts of a whole tree to scope the bare generated names to the files a
/// file can actually see, and to drop the archetypes whose emitted shape
/// permits the subtype anyway (zorphy #1015 review).
class ArchetypeFacts {
  /// Generated concrete names declared here (`$Response` -> `Response`).
  final Set<String> generatedTypes;

  /// The [generatedTypes] subset whose declaration carries `@ZorphyIntent`:
  /// an intent leaf is emitted as a plain concrete class, never `final`.
  final Set<String> intentTypes;

  /// Every top-level type name declared here, generated concrete names
  /// included, so an importer can recognise a shadowing local declaration.
  final Set<String> declaredTypes;

  /// Supertype names named by declarations carrying an archetype annotation
  /// (generated hierarchy members): these archetypes are not leaves, so v3
  /// emits them `sealed` / `abstract`, not `final`.
  final Set<String> annotatedSuperTypes;

  /// `import` / `export` URIs of this file.
  final List<String> importedUris;

  /// `part` / `part of` URIs of this file: the other files of its library.
  final List<String> partUris;

  const ArchetypeFacts({
    this.generatedTypes = const <String>{},
    this.intentTypes = const <String>{},
    this.declaredTypes = const <String>{},
    this.annotatedSuperTypes = const <String>{},
    this.importedUris = const <String>[],
    this.partUris = const <String>[],
  });
}

/// The v2 -> v3 rewriter.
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

  /// Whether [declaration] carries [name], v2 or v3, prefixed or not.
  static bool _hasAnnotation(AnnotatedNode declaration, String name) {
    for (final meta in declaration.metadata) {
      if (_annotationName(meta) == name) return true;
    }
    return false;
  }

  /// Whether [declaration] carries any zorphy archetype annotation, v2 or v3.
  static bool _hasArchetypeAnnotation(AnnotatedNode declaration) {
    for (final meta in declaration.metadata) {
      if (archetypeAnnotations.contains(_annotationName(meta))) return true;
    }
    return false;
  }

  /// The simple annotation name: the analyzer keeps the import prefix in
  /// `Annotation.name.name` (`@z.ZorphyValue` -> `z.ZorphyValue`), and only
  /// the last segment names the annotation.
  static String _annotationName(Annotation meta) =>
      meta.name.name.split('.').last;

  /// The declared type name of [declaration], or null for a declaration that
  /// names no type (a function, a variable, a typedef).
  static String? _typeNameOf(CompilationUnitMember declaration) {
    if (declaration is ClassDeclaration) {
      return declaration.namePart.typeName.lexeme;
    }
    if (declaration is ClassTypeAlias) return declaration.name.lexeme;
    if (declaration is EnumDeclaration) {
      return declaration.namePart.typeName.lexeme;
    }
    if (declaration is MixinDeclaration) return declaration.name.lexeme;
    return null;
  }

  /// `import` and `export` URIs of [unit].
  static List<String> _importedUris(CompilationUnit unit) {
    final uris = <String>[];
    for (final directive in unit.directives) {
      if (directive is ImportDirective) {
        final uri = directive.uri.stringValue;
        if (uri != null) uris.add(uri);
      } else if (directive is ExportDirective) {
        final uri = directive.uri.stringValue;
        if (uri != null) uris.add(uri);
      }
    }
    return uris;
  }

  /// `part` and `part of` URIs of [unit].
  static List<String> _partUris(CompilationUnit unit) {
    final uris = <String>[];
    for (final directive in unit.directives) {
      StringLiteral? literal;
      if (directive is PartDirective) literal = directive.uri;
      if (directive is PartOfDirective) literal = directive.uri;
      final uri = literal?.stringValue;
      if (uri != null) uris.add(uri);
    }
    return uris;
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

  static CompilationUnit? _parse(String source) {
    try {
      return parseString(content: source).unit;
    } on ArgumentError {
      // An unparseable file is left untouched — never edit blind.
      return null;
    }
  }

  /// The concrete type name a v2 declaration generates (`$User` -> `User`).
  static String _generatedName(String declarationName) =>
      declarationName.startsWith(r'$')
      ? declarationName.substring(1)
      : declarationName;

  /// Every class declared in [unit], keyed by its declared name.
  static Map<String, ClassDeclaration> _classesIn(CompilationUnit unit) {
    final classes = <String, ClassDeclaration>{};
    for (final declaration in unit.declarations) {
      if (declaration is ClassDeclaration) {
        classes[declaration.namePart.typeName.lexeme] = declaration;
      }
    }
    return classes;
  }

  /// Whether [declaration] declares a USABLE `id` field or getter DIRECTLY
  /// (not inherited). Used to build the whole-tree entity-root set.
  ///
  /// A field/getter named `id` is NOT a usable identity when:
  ///  - its declared type is one of the class's own type parameters
  ///    (`class DeleteParams<I> { final I id; }`) — the v3 generator requires
  ///    a `String` or `int` principal key
  ///    (`HierarchyResolver._principalKeyProblem`), so such a class must
  ///    migrate to `@ZorphyValue()`, not
  ///    `@ZorphyEntity(principalKey: #id)` (zorphy #274); or
  ///  - its declared type is NULLABLE (`String? id`) — a principal key must be
  ///    non-nullable, so assigning one fails the next build with ZORPHY_E001
  ///    (zorphy #961). Nullability is resolved through the unit's own
  ///    [typedefs] too: `typedef Id = String?; Id get id;` is nullable even
  ///    though the declaration carries no literal `?` (zorphy #966).
  static bool _declaresId(
    ClassDeclaration declaration,
    Map<String, _TypedefAlias> typedefs,
  ) {
    final typeParameters = <String>{
      for (final parameter
          in declaration.namePart.typeParameters?.typeParameters ??
              const <TypeParameter>[])
        parameter.name.lexeme,
    };
    for (final member in declaration.body.members) {
      if (member is FieldDeclaration) {
        for (final variable in member.fields.variables) {
          if (variable.name.lexeme != 'id') {
            continue;
          }
          final type = member.fields.type;
          if (_isTypeParameter(type, typeParameters)) return false;
          if (_isNullable(type, typedefs)) return false;
          return true;
        }
      } else if (member is MethodDeclaration &&
          member.isGetter &&
          member.name.lexeme == 'id') {
        final type = member.returnType;
        if (_isTypeParameter(type, typeParameters)) return false;
        if (_isNullable(type, typedefs)) return false;
        return true;
      }
    }
    return false;
  }

  /// Whether [type] annotates a NULLABLE type: it carries a `?`, or it names a
  /// same-file typedef whose aliased type (transitively) does.
  ///
  /// Imported typedefs are deliberately not resolved: the codemod works on
  /// syntax only and has no element model, so an alias declared in this unit
  /// is the whole resolvable scope (zorphy #966). A generic alias is expanded
  /// with its use site's type arguments substituted for its parameters
  /// (`typedef Nullable<T> = T?;` used as `Nullable<String>` is nullable), and
  /// a malformed cyclic chain stops at [maxAliasDepth] (zorphy #968).
  static bool _isNullable(
    TypeAnnotation? type,
    Map<String, _TypedefAlias> typedefs,
  ) {
    return _isNullableIn(type, typedefs, const <String, TypeAnnotation>{}, 0);
  }

  /// [maxAliasDepth] bounds alias expansion: valid Dart rejects cyclic
  /// typedefs, so a cycle here is malformed input that must not hang.
  static const int maxAliasDepth = 32;

  static bool _isNullableIn(
    TypeAnnotation? type,
    Map<String, _TypedefAlias> typedefs,
    Map<String, TypeAnnotation> environment,
    int depth,
  ) {
    if (depth > maxAliasDepth) return false;
    var current = type;
    while (current != null) {
      if (current.question != null) return true;
      if (current is! NamedType) return false;
      final name = current.name.lexeme;
      final arguments =
          current.typeArguments?.arguments ?? const <TypeAnnotation>[];
      if (arguments.isEmpty && environment.containsKey(name)) {
        current = environment[name];
      } else {
        final alias = typedefs[name];
        if (alias == null) return false;
        if (alias.parameters.isEmpty) {
          current = alias.body;
        } else {
          final substituted = <String, TypeAnnotation>{...environment};
          for (
            var i = 0;
            i < alias.parameters.length && i < arguments.length;
            i++
          ) {
            substituted[alias.parameters[i]] = _resolveAlias(
              arguments[i],
              environment,
              0,
            );
          }
          return _isNullableIn(alias.body, typedefs, substituted, depth + 1);
        }
      }
      depth++;
      if (depth > maxAliasDepth) return false;
    }
    return false;
  }

  /// [type] with bare references to [environment] parameters expanded, so a
  /// substituted type argument never points back at the alias parameter it
  /// replaces (`typedef Bar<T> = Foo<T>;` must pass Foo the OUTER `T`).
  static TypeAnnotation _resolveAlias(
    TypeAnnotation type,
    Map<String, TypeAnnotation> environment,
    int depth,
  ) {
    if (depth > maxAliasDepth) return type;
    if (type is NamedType && type.typeArguments == null) {
      final bound = environment[type.name.lexeme];
      if (bound != null) return _resolveAlias(bound, environment, depth + 1);
    }
    return type;
  }

  /// The unit's top-level `typedef Name<Params> = Type;` aliases, keyed by
  /// name.
  ///
  /// Only the `=` form is collected; a function typedef (`typedef F();`) never
  /// denotes an `id` type. The map is threaded into [_isNullable] so a
  /// nullable identity is recognised through its alias (zorphy #966).
  static Map<String, _TypedefAlias> _typedefsIn(CompilationUnit unit) {
    final typedefs = <String, _TypedefAlias>{};
    for (final declaration in unit.declarations) {
      if (declaration is GenericTypeAlias) {
        typedefs[declaration.name.lexeme] = _TypedefAlias([
          for (final parameter
              in declaration.typeParameters?.typeParameters ??
                  const <TypeParameter>[])
            parameter.name.lexeme,
        ], declaration.type);
      }
    }
    return typedefs;
  }

  /// Whether [type] is a BARE reference to one of [typeParameters] (e.g. `I`
  /// in `class Foo<I>`), as opposed to a concrete type such as `String` or a
  /// parameterized type such as `List<I>`.
  static bool _isTypeParameter(
    TypeAnnotation? type,
    Set<String> typeParameters,
  ) {
    return type is NamedType &&
        type.typeArguments == null &&
        typeParameters.contains(type.name.lexeme);
  }

  /// Type names generated by the v2 annotations declared in [unit].
  static Set<String> _zorphyTypes(CompilationUnit unit) {
    final types = <String>{};
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      for (final meta in declaration.metadata) {
        final name = meta.name.name;
        if (name == 'Zorphy' || name == 'Zorphy2' || name == 'ZorphySealed') {
          types.add(_generatedName(declaration.namePart.typeName.lexeme));
        }
      }
    }
    return types;
  }

  /// Variables, parameters and fields declared with a zorphy type, mapped to
  /// that type's name. The type is needed to rewrite a typed instance's
  /// `fromJson` into the static `Type.fromWire(...)` call (#238).
  static Map<String, String> _zorphyVariables(
    CompilationUnit unit,
    Set<String> types,
  ) {
    final names = <String, String>{};
    unit.visitChildren(_TypedVariableVisitor(types, names));
    return names;
  }

  /// Rewrites the `@Zorphy` / `@Zorphy2` / `@ZorphySealed` class annotations.
  static void _collectAnnotations(
    CompilationUnit unit,
    Map<String, ClassDeclaration> classes,
    Map<String, _TypedefAlias> typedefs,
    Set<String> knownTypes,
    Set<String> knownEntityRoots,
    Map<String, List<String>> inheritanceEdges,
    List<_Span> spans,
  ) {
    final entityClasses = _entityClasses(
      classes,
      typedefs,
      knownTypes,
      knownEntityRoots,
      inheritanceEdges,
    );
    for (final declaration in unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      for (final meta in declaration.metadata) {
        final name = meta.name.name;
        String? replacement;
        if (name == 'Zorphy' || name == 'Zorphy2') {
          final hasId = entityClasses.contains(
            declaration.namePart.typeName.lexeme,
          );
          if (hasId) {
            replacement = '@ZorphyEntity(principalKey: #id)';
          } else if (_hasExplicitSubTypes(meta)) {
            // A v2 union base declares its variants through `explicitSubTypes:`
            // (#961). Without a usable identity it is a union, not a value.
            replacement = '@ZorphyUnion()';
          } else {
            replacement = '@ZorphyValue()';
          }
        } else if (name == 'ZorphySealed') {
          replacement = '@ZorphyUnion()';
        }
        if (replacement != null) {
          spans.add(_Span(meta.offset, meta.end, replacement));
        }
      }
    }
  }

  /// Whether [meta] carries an `explicitSubTypes:` argument.
  ///
  /// v2 expressed a sealed union base by listing its variants this way; v3
  /// names the base `@ZorphyUnion()` instead.
  static bool _hasExplicitSubTypes(Annotation meta) {
    final arguments = meta.arguments?.arguments;
    if (arguments == null) return false;
    for (final argument in arguments) {
      if (argument is NamedArgument &&
          argument.name.lexeme == 'explicitSubTypes') {
        return true;
      }
    }
    return false;
  }

  /// Class names that migrate to `@ZorphyEntity`, decided per LINKED
  /// HIERARCHY rather than per class.
  ///
  /// The v3 resolver rejects a subtype whose archetype differs from a
  /// declared parent's (ZORPHY_E002), so one class with an unusable identity
  /// (nullable, a bare type parameter, ...) takes every class the resolver
  /// links to it with it. `@ZorphyUnion` lowers to the value archetype, so
  /// Union and Value members may share a hierarchy; only an entity-vs-value
  /// mix is rejected. A hierarchy therefore stays entities only when EVERY
  /// linked member has a usable identity (zorphy #966).
  ///
  /// Nodes are the classes that can carry an archetype: a local class with a
  /// v2 annotation, or a whole-tree name the first pass knows
  /// ([knownTypes]/[knownEntityRoots]). An unannotated class the resolver
  /// never links (e.g. a plain base) therefore cannot demote an annotated
  /// child. [inheritanceEdges] supplies the cross-file parent/child links.
  static Set<String> _entityClasses(
    Map<String, ClassDeclaration> classes,
    Map<String, _TypedefAlias> typedefs,
    Set<String> knownTypes,
    Set<String> knownEntityRoots,
    Map<String, List<String>> inheritanceEdges,
  ) {
    bool isNode(String name) {
      final local = classes[name];
      if (local != null) return _hasV2Annotation(local);
      if (knownEntityRoots.contains(name) || knownTypes.contains(name)) {
        return true;
      }
      // `knownTypes` carries generated names (`Entity` for `$Entity`); the
      // hierarchy maps use declaration names.
      return name.startsWith(r'$') && knownTypes.contains(name.substring(1));
    }

    final nodes = <String>{
      ...classes.keys,
      ...knownEntityRoots,
      ...inheritanceEdges.keys,
      for (final parents in inheritanceEdges.values) ...parents,
    }.where(isNode).toSet();

    final adjacency = <String, Set<String>>{};

    /// The nearest linked archetype nodes at or above [name].
    ///
    /// The v3 resolver links a class to its NEAREST ARCHETYPE-ANNOTATED
    /// ancestor across the full supertype chain, so an unannotated
    /// intermediate (`$Child extends Mid`, `Mid extends $Base`) cannot split
    /// one hierarchy into two components (zorphy #968).
    Set<String> nearestNodes(String name, Set<String> seen) {
      if (nodes.contains(name)) return <String>{name};
      if (!seen.add(name)) return const <String>{};
      final nearest = <String>{};
      final local = classes[name];
      if (local != null) {
        for (final parent in _superTypeNames(local)) {
          nearest.addAll(nearestNodes(parent, seen));
        }
      }
      for (final parent in inheritanceEdges[name] ?? const <String>[]) {
        nearest.addAll(nearestNodes(parent, seen));
      }
      return nearest;
    }

    void link(String child, String parent) {
      if (!nodes.contains(child)) return;
      for (final node in nearestNodes(parent, <String>{})) {
        (adjacency[child] ??= <String>{}).add(node);
        (adjacency[node] ??= <String>{}).add(child);
      }
    }

    for (final entry in classes.entries) {
      for (final parent in _superTypeNames(entry.value)) {
        link(entry.key, parent);
      }
    }
    for (final entry in inheritanceEdges.entries) {
      for (final parent in entry.value) {
        link(entry.key, parent);
      }
    }

    final hasId = <String, bool>{
      for (final node in nodes)
        node:
            !_isSealed(node, classes) &&
            _hasId(
              node,
              classes,
              knownEntityRoots,
              inheritanceEdges,
              typedefs,
              <String>{},
            ),
    };

    final entityClasses = <String>{};
    final seen = <String>{};
    for (final start in nodes) {
      if (!seen.add(start)) continue;
      final component = <String>[start];
      final pending = <String>[start];
      while (pending.isNotEmpty) {
        final node = pending.removeLast();
        for (final next in adjacency[node] ?? const <String>{}) {
          // `continue` on the ALREADY-SEEN side, not `if (seen.add(...))`:
          // the walk's only guard has to be a shape whose inversion stops the
          // loop instead of feeding it. Inverting this one skips every
          // neighbour, so the component stays at its start; inverting
          // `if (seen.add(next)) { ... }` re-pushes every visited neighbour
          // forever, which grew `pending`/`component` until the host ran out
          // of memory (zorphy#1012: the shard that killed its runner, exit 143,
          // five attempts in a row).
          if (!seen.add(next)) continue;
          component.add(next);
          pending.add(next);
        }
        // A walk cannot legitimately hold more nodes than the graph has. A
        // guard broken by a mutation, or by input this was never built for,
        // must fail HERE — fast and with a name — never by consuming the host.
        if (component.length > nodes.length) {
          throw StateError(
            'hierarchy walk expanded to ${component.length} nodes; '
            'the graph has ${nodes.length}',
          );
        }
      }
      if (component.every((node) => hasId[node] ?? false)) {
        entityClasses.addAll(component);
      }
    }
    return entityClasses;
  }

  /// Whether [declaration] carries a v2 zorphy annotation.
  static bool _hasV2Annotation(ClassDeclaration declaration) {
    for (final meta in declaration.metadata) {
      final name = meta.name.name;
      if (name == 'Zorphy' || name == 'Zorphy2' || name == 'ZorphySealed') {
        return true;
      }
    }
    return false;
  }

  /// Whether [name] is a locally declared `@ZorphySealed` class.
  ///
  /// Every `@ZorphySealed` migrates to `@ZorphyUnion()`, which lowers to the
  /// value archetype, so the class can never be an entity member even when it
  /// declares a usable `id` (zorphy #968).
  static bool _isSealed(String name, Map<String, ClassDeclaration> classes) {
    final declaration = classes[name];
    if (declaration == null) return false;
    for (final meta in declaration.metadata) {
      if (meta.name.name == 'ZorphySealed') return true;
    }
    return false;
  }

  /// Resolve [name] through a declaration in the CURRENT FILE first; only
  /// consult the whole-tree root set / inheritance edges for parents that are
  /// not declared locally. This keeps a same-named global entity from
  /// overriding a local non-entity parent (#238), while [inheritanceEdges]
  /// carries classification transitively through cross-file parents.
  /// [seen] breaks cycles in malformed hierarchies.
  static bool _hasId(
    String name,
    Map<String, ClassDeclaration> classes,
    Set<String> knownEntityRoots,
    Map<String, List<String>> inheritanceEdges,
    Map<String, _TypedefAlias> typedefs,
    Set<String> seen,
  ) {
    if (!seen.add(name)) return false;

    final local = classes[name];
    if (local != null) {
      if (_declaresId(local, typedefs)) return true;
      for (final parent in _superTypeNames(local)) {
        if (_hasId(
          parent,
          classes,
          knownEntityRoots,
          inheritanceEdges,
          typedefs,
          seen,
        )) {
          return true;
        }
      }
      return false;
    }

    if (knownEntityRoots.contains(name)) return true;
    for (final parent in inheritanceEdges[name] ?? const <String>[]) {
      if (_hasId(
        parent,
        classes,
        knownEntityRoots,
        inheritanceEdges,
        typedefs,
        seen,
      )) {
        return true;
      }
    }
    return false;
  }

  /// Direct superclass / mixin / interface names of [declaration].
  ///
  /// Covers every declaration that can subtype something: a class, a class
  /// type alias (`class C = Base with M implements I;`), an enum and a mixin.
  /// A mixin's `on` constraint is not a supertype edge and is not listed.
  static List<String> _superTypeNames(CompilationUnitMember declaration) {
    final names = <String>[];
    void addAll(Iterable<NamedType> types) {
      for (final type in types) {
        names.add(type.name.lexeme);
      }
    }

    if (declaration is ClassDeclaration) {
      final extendsClause = declaration.extendsClause;
      if (extendsClause != null) {
        names.add(extendsClause.superclass.name.lexeme);
      }
      final withClause = declaration.withClause;
      if (withClause != null) addAll(withClause.mixinTypes);
      final implementsClause = declaration.implementsClause;
      if (implementsClause != null) addAll(implementsClause.interfaces);
    } else if (declaration is ClassTypeAlias) {
      names.add(declaration.superclass.name.lexeme);
      addAll(declaration.withClause.mixinTypes);
      final implementsClause = declaration.implementsClause;
      if (implementsClause != null) addAll(implementsClause.interfaces);
    } else if (declaration is EnumDeclaration) {
      final withClause = declaration.withClause;
      if (withClause != null) addAll(withClause.mixinTypes);
      final implementsClause = declaration.implementsClause;
      if (implementsClause != null) addAll(implementsClause.interfaces);
    } else if (declaration is MixinDeclaration) {
      final implementsClause = declaration.implementsClause;
      if (implementsClause != null) addAll(implementsClause.interfaces);
    }
    return names;
  }

  /// [_superTypeNames] with every name expanded through the file's typedef
  /// aliases, so `typedef ResponseAlias = Response; ... extends ResponseAlias`
  /// matches `Response` (zorphy #1015 review).
  static List<String> _resolvedSuperTypeNames(
    CompilationUnitMember declaration,
    Map<String, _TypedefAlias> typedefs,
  ) {
    return [
      for (final name in _superTypeNames(declaration))
        ..._typedefTargets(name, typedefs, <String>{}),
    ];
  }

  /// The final target of [name]'s typedef alias chain, guarding cycles.
  ///
  /// A generic alias (`typedef Alias<T> = ...`) is not expanded: substituting
  /// its argument safely is out of scope, so the alias name itself is kept.
  static List<String> _typedefTargets(
    String name,
    Map<String, _TypedefAlias> typedefs,
    Set<String> seen,
  ) {
    if (!seen.add(name)) return const <String>[];
    final alias = typedefs[name];
    final body = alias?.body;
    if (alias == null || alias.parameters.isNotEmpty || body is! NamedType) {
      return [name];
    }
    return _typedefTargets(body.name.lexeme, typedefs, seen);
  }

  /// Rewrites zorphy `.fromJson(...)` / `.toJson()` call sites to wire codecs.
  static void _collectCodecs(
    CompilationUnit unit,
    String source,
    Set<String> types,
    Map<String, String> variables,
    List<_Span> spans,
  ) {
    final visitor = _CodecVisitor();
    unit.visitChildren(visitor);

    // One trust-boundary TODO per physical line, indented like the call it
    // guards. De-duplicating stops two codecs on one line stacking comments.
    final todoLines = <int>{};
    for (final call in visitor.calls) {
      final methodName = call.methodName;
      final name = methodName.name;
      if (name != 'fromJson' && name != 'toJson') continue;
      final target = call.target;
      if (!_isZorphyCall(target, types, variables)) continue;

      final start = methodName.offset;
      // The generated `fromWire` is STATIC. A call on a typed instance would
      // therefore still fail analysis — rewrite the receiver to its declared
      // type so `codec.fromJson(map)` becomes `Product.fromWire(map)` (#238).
      if (name == 'fromJson' &&
          target is SimpleIdentifier &&
          variables.containsKey(target.name)) {
        spans.add(_Span(target.offset, target.end, variables[target.name]!));
      }
      spans.add(
        _Span(
          start,
          start + name.length,
          name == 'fromJson' ? 'fromWire' : 'toWire',
        ),
      );
      if (name == 'fromJson') {
        // `fromWire` returns `ZorphyBoundaryResult<T>`, not `T`. Append
        // `.getOrThrow()` wherever the result is consumed as a value, so
        // arguments, operands, collection elements and chained access stay
        // type-correct (#235 Case 1, #238). A genuinely discarded call keeps
        // the wrapped result.
        if (_needsUnwrap(call)) {
          final end = call.offset + call.length;
          spans.add(_Span(end, end, '.getOrThrow()'));
        }
        final lineStart = _lineStart(source, call.offset);
        if (todoLines.add(lineStart)) {
          spans.add(
            _Span(
              lineStart,
              lineStart,
              '${_indentOf(source, lineStart)}$trustBoundaryTodo\n',
            ),
          );
        }
      }
    }
  }

  /// Whether [call]'s result is consumed as a value, so the
  /// `ZorphyBoundaryResult<T>` must be unwrapped with `.getOrThrow()` to keep
  /// the consumer type-correct (#235, #238).
  ///
  /// Every position is value-consuming except a genuinely DISCARDED call —
  /// a standalone expression statement (optionally parenthesized). An
  /// argument, a binary operand, a conditional branch, a typed collection
  /// element, a chained member access or a parenthesized return all expect a
  /// bare `T` there, so leaving the result wrapped would not type-check.
  static bool _needsUnwrap(MethodInvocation call) {
    AstNode node = call;
    while (true) {
      final parent = node.parent;
      if (parent == null) return true;
      if (parent is ExpressionStatement && parent.expression == node) {
        return false;
      }
      // Parentheses are transparent: `((call));` is still a discarded call.
      if (parent is ParenthesizedExpression) {
        node = parent;
        continue;
      }
      return true;
    }
  }

  /// Whether the receiver is a known zorphy type (static call) or a variable
  /// declared with one (typed instance call). Unknown receivers are untouched.
  static bool _isZorphyCall(
    Expression? target,
    Set<String> types,
    Map<String, String> variables,
  ) {
    if (target is! SimpleIdentifier) return false;
    final name = target.name;
    return types.contains(name) || variables.containsKey(name);
  }

  static int _lineStart(String source, int offset) {
    // Walk the text before the offset for the last newline. Using the prefix
    // avoids an `offset - 1` index boundary (the offset is always an
    // identifier start, never a newline, so the two forms are equivalent).
    final idx = source.substring(0, offset).lastIndexOf('\n');
    return idx < 0 ? 0 : idx + 1;
  }

  /// Leading whitespace of the line starting at [lineStart].
  static String _indentOf(String source, int lineStart) {
    var i = lineStart;
    while (i < source.length) {
      final codeUnit = source.codeUnitAt(i);
      if (codeUnit != 0x20 && codeUnit != 0x09) break;
      i++;
    }
    return source.substring(lineStart, i);
  }

  static String _apply(String source, List<_Span> spans) {
    final sorted = [...spans]..sort((a, b) => b.start.compareTo(a.start));
    var result = source;
    for (final span in sorted) {
      result = result.replaceRange(span.start, span.end, span.text);
    }
    return result;
  }
}

/// Records whether any `@JsonKey` annotation survives in a unit, so the
/// import bridger knows when the explicit `json_annotation` import is owed.
class _JsonKeyVisitor extends RecursiveAstVisitor<void> {
  bool found = false;

  // Deliberately does not descend into the annotation: an annotation's
  // children are argument expressions, and an annotation can never appear
  // inside one, so there is nothing nested to find.
  @override
  void visitAnnotation(Annotation node) {
    if (V3Codemod._annotationName(node) == 'JsonKey') found = true;
  }
}

/// Records whether a unit still references a symbol `json_annotation` provides,
/// so the bridger never removes an import another declaration needs.
class _JsonAnnotationSymbolVisitor extends RecursiveAstVisitor<void> {
  bool found = false;

  // An identifier has no child nodes worth descending into, so the traversal
  // driven by the parents' `visitChildren` already reaches every one.
  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (V3Codemod._jsonAnnotationSymbols.contains(node.name)) found = true;
  }
}

/// Collects every `.<method>(...)` invocation so codec calls can be filtered
/// by receiver type.
class _CodecVisitor extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> calls = [];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    calls.add(node);
    node.visitChildren(this);
  }
}

/// Records variables whose declared type is a known zorphy type, so instance
/// calls such as `user.toJson()` can be scoped as tightly as static ones and
/// a typed instance's `codec.fromJson(...)` can be rewritten to the static
/// `Type.fromWire(...)` call.
class _TypedVariableVisitor extends RecursiveAstVisitor<void> {
  _TypedVariableVisitor(this.types, this.names);

  final Set<String> types;
  final Map<String, String> names;

  void _record(TypeAnnotation? type, String name) {
    if (type is NamedType && types.contains(type.name.lexeme)) {
      names[name] = type.name.lexeme;
    }
  }

  @override
  void visitVariableDeclarationList(VariableDeclarationList node) {
    for (final variable in node.variables) {
      _record(node.type, variable.name.lexeme);
    }
    super.visitVariableDeclarationList(node);
  }

  void _recordParameter(FormalParameter node) {
    final name = node.name;
    if (name != null) _record(node.type, name.lexeme);
  }

  // analyzer 14.7 dispatches concrete parameters through the visitXParameter
  // hooks, not the abstract `visitFormalParameter`. All three hooks record the
  // formal's own type annotation: the explicitly typed spellings
  // (`decode(U u)`, `Holder(U this.u)`, `Child(U super.u)`) declare a
  // zorphy-typed name exactly like a typed variable does, while the untyped
  // spellings (`Foo(this.user)` / `super.user`) have a null type and record
  // nothing.
  // None of these hooks recurse into children: a formal's subtree (metadata,
  // type annotation, name) holds no VariableDeclarationList.
  @override
  void visitRegularFormalParameter(RegularFormalParameter node) {
    _recordParameter(node);
  }

  @override
  void visitFieldFormalParameter(FieldFormalParameter node) {
    _recordParameter(node);
  }

  @override
  void visitSuperFormalParameter(SuperFormalParameter node) {
    _recordParameter(node);
  }
}
