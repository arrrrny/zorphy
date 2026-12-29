/// The `@JsonKey` -> `@ZorphyField` bridge and its `json_annotation` import handling.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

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
void _collectJsonKeys(CompilationUnit unit, String source, List<_Span> spans) {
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
      for (final argument in meta.arguments?.arguments ?? const <Argument>[]) {
        if (argument is NamedArgument) {
          final name = argument.name.lexeme;
          final text = argument.toSource();
          if (name == 'name') {
            kept.add('wireName${text.substring(name.length)}');
          } else if (name == 'ignore' ||
              name == 'includeIfNull' ||
              name == 'unknownEnumValue') {
            // `includeIfNull` and `unknownEnumValue` are native @ZorphyField
            // options since #1275 — carry them instead of dropping them into
            // a TODO (issue #1460).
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
Iterable<Annotation> _memberMetadata(ClassDeclaration declaration) sync* {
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
Annotation? _archetypeAnnotation(AnnotatedNode declaration) {
  for (final meta in declaration.metadata) {
    if (V3Codemod.archetypeAnnotations.contains(_annotationName(meta))) {
      return meta;
    }
  }
  return null;
}

/// The import prefix of [meta]'s annotation (`z.` for `@z.Zorphy2`), or ''.
String _annotationPrefix(Annotation meta) {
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
String _ensureJsonAnnotationImport(String source) {
  // Cheap pre-check: without a `JsonKey` and without the import in the text
  // neither the import nor its removal can be owed, so the file is not
  // parsed a second time.
  if (!source.contains('JsonKey') &&
      !source.contains(V3Codemod.jsonAnnotationImportUri)) {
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
    return _insertJsonAnnotationImport(source, unit);
  }
  // Every `@JsonKey` was bridged. The import is dead unless another
  // `json_annotation` symbol (or a prefixed reference) still needs it.
  if (import == null || import.prefix != null) return source;
  if (_referencesJsonAnnotationSymbol(unit)) return source;
  return _removeImport(source, import);
}

/// Inserts the explicit `json_annotation` import at [unit]'s sorted position.
String _insertJsonAnnotationImport(String source, CompilationUnit unit) {
  final offset = _importInsertionOffset(source, unit);
  final needsBreak = offset > 0 && source.codeUnitAt(offset - 1) != 0x0a;
  final text =
      "${needsBreak ? '\n' : ''}import '${V3Codemod.jsonAnnotationImportUri}';\n";
  return '${source.substring(0, offset)}$text${source.substring(offset)}';
}

/// The `package:json_annotation` import of [unit], or null when absent.
ImportDirective? _jsonAnnotationImport(CompilationUnit unit) {
  for (final directive in unit.directives) {
    if (directive is ImportDirective &&
        directive.uri.stringValue == V3Codemod.jsonAnnotationImportUri) {
      return directive;
    }
  }
  return null;
}

/// Marker the part-file TODO opens with, so the runner can recognise and
/// remove it once the owning library carries the import.
const String _partImportTodoMarker = 'TODO(zorphy-migrate): add import';

/// Leaves a TODO in a part file that still carries a `@JsonKey`: the part
/// cannot declare the import its library needs (zorphy#1069).
String _insertPartImportTodo(String source, PartOfDirective directive) {
  final lineEnd = source.indexOf('\n', directive.end);
  final offset = lineEnd < 0 ? source.length : lineEnd + 1;
  final todo =
      '// $_partImportTodoMarker '
      "'${V3Codemod.jsonAnnotationImportUri}'; to the library that owns this part "
      '(zorphy#1069).';
  return source.replaceRange(
    offset,
    offset,
    '${lineEnd < 0 ? '\n' : ''}$todo\n',
  );
}

/// Removes the part-file TODO line, if present.
String _removePartImportTodo(String source) {
  if (!source.contains(_partImportTodoMarker)) return source;
  final lines = source.split('\n');
  return lines
      .where((line) => !line.contains(_partImportTodoMarker))
      .join('\n');
}

/// Removes [directive]'s whole line from [source].
String _removeImport(String source, ImportDirective directive) {
  final start = _lineStart(source, directive.offset);
  final lineEnd = source.indexOf('\n', directive.end);
  final end = lineEnd < 0 ? source.length : lineEnd + 1;
  return source.replaceRange(start, end, '');
}

/// The public names `package:json_annotation` exposes (4.12.0), so an import
/// is only dropped when no other of its symbols is referenced.
const Set<String> _jsonAnnotationSymbols = {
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
bool _referencesJsonAnnotationSymbol(CompilationUnit unit) {
  final visitor = _JsonAnnotationSymbolVisitor();
  unit.visitChildren(visitor);
  return visitor.found;
}

/// Whether [unit] declares a class carrying a zorphy archetype annotation.
bool _carriesArchetype(CompilationUnit unit) {
  for (final declaration in unit.declarations) {
    if (_hasArchetypeAnnotation(declaration)) return true;
  }
  return false;
}

/// Whether any `@JsonKey` annotation is left anywhere in [unit].
bool _carriesJsonKey(CompilationUnit unit) {
  final visitor = _JsonKeyVisitor();
  unit.visitChildren(visitor);
  return visitor.found;
}

/// Offset at which the `json_annotation` import keeps the file's directive
/// order: `dart:` imports, then `package:` imports alphabetically, then
/// relative ones.
int _importInsertionOffset(String source, CompilationUnit unit) {
  final imports = <ImportDirective>[];
  LibraryDirective? library;
  for (final directive in unit.directives) {
    if (directive is ImportDirective) imports.add(directive);
    if (directive is LibraryDirective) library = directive;
  }
  for (final directive in imports) {
    if (_importSortsAfter(
      directive.uri.stringValue ?? '',
      V3Codemod.jsonAnnotationImportUri,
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
int _headerEndOffset(String source) {
  final header = RegExp(r'^(?:[ \t]*//[^\n]*\n)*').firstMatch(source);
  return header?.end ?? 0;
}

/// Whether [uri] sorts after [target] in Dart's directive order.
bool _importSortsAfter(String uri, String target) {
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
