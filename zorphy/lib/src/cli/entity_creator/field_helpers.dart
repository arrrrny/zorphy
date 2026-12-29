part of '../entity_creator.dart';

/// The AST-based field insertion (issue #1456).
///
/// Replaces the old whole-file regex edit: the entity class is located as an
/// exact `ClassDeclaration` (not a regex over the entire file — which is why
/// a two-class file `$Foo`/`$Bar` grew the wrong class), duplicate field
/// names are rejected against the target class's members, the missing
/// imports are computed by [ImportResolver] for the new field types only,
/// and the result is formatted with [DartFormatter]. Insertion offsets come
/// from the AST, so space-containing types (`Map<String, int>`,
/// `(double, double)`) no longer break the anchor.
///
/// Returns the new content and the imports that were added.
({String content, List<String> addedImports}) _insertFields(
  String content,
  String className, // formatted, e.g. 'Foo' (no `$` prefix)
  List<FieldDefinition> fields,
  ImportResolver importResolver,
) {
  final parsed = parseString(content: content);
  // analyzer 14 always returns a unit; a hard syntax error shows up as an
  // error-severity diagnostic, so reject those instead of editing around
  // them (the old code wrote into whatever text it matched).
  if (parsed.errors.any((e) => e.severity.name == 'error')) {
    throw Exception(
      'Could not parse entity file — the source does not parse as Dart',
    );
  }
  final unit = parsed.unit;

  // Target the EXACT `$ClassName` archetype declaration. A bare (non-$)
  // class with the same name is NOT the entity — matching it would silently
  // edit a non-archetype class — so the lookup fails cleanly instead (the
  // pre-existing runtime test pins this).
  final target = _findEntityClass(unit, className);
  if (target == null) {
    throw Exception('Could not find class definition');
  }

  // Nothing to add: the class was just validated above, so return the
  // content unchanged. (Short-circuiting BEFORE the class check would
  // wrongly succeed on a missing class — typed_exception_handling_test.)
  if (fields.isEmpty) return (content: content, addedImports: const <String>[]);

  // Duplicate check against the TARGET class's members (getters, methods,
  // fields, constructors) — the old code appended a duplicate silently.
  final memberNames = _classMemberNames(target.body);
  for (final field in fields) {
    if (memberNames.contains(field.name)) {
      throw ArgumentError('Field "${field.name}" already exists on $className');
    }
  }

  // Missing imports for the new field types, diffed against the file's
  // existing import URIs (ImportResolver owns the sibling/enum/umbrella
  // rules). Only the new fields need resolving; existing imports are trusted.
  final existingUris = <String>{};
  for (final directive in unit.directives) {
    if (directive is ast.ImportDirective) {
      final uri = _importUriOf(
        content.substring(directive.offset, directive.end),
      );
      if (uri != null) existingUris.add(uri);
    }
  }
  final addedImports = <String>[];
  for (final import in importResolver.resolveImports(className, fields)) {
    final uri = _importUriOf(import);
    if (uri != null &&
        !existingUris.contains(uri) &&
        !addedImports.contains(import)) {
      addedImports.add(import);
    }
  }

  // Insertion offsets from the AST:
  //  - fields: just before the target class body's closing brace (offset
  //    body.end - 1 is the `}`), so the new members land after the last one
  //    whatever its type text,
  //  - imports: after the last import directive, or before the `part`
  //    directive when the file has none (imports must precede it).
  final fieldInsertOffset = target.body.end - 1; // the closing brace
  final importInsertOffset = _importInsertionOffset(unit);

  // Apply the higher offset first so the lower one stays valid; the import
  // edit is below the class, the field edit inside it, so fields first.
  var result = content;
  final fieldBody = EntityTemplateGenerator.generateFieldInsertions(fields)
      .trim();
  var fieldText = fieldBody;
  if (result[fieldInsertOffset - 1] != '\n') fieldText = '\n$fieldText';
  result = _splice(result, fieldInsertOffset, '$fieldText\n');

  if (addedImports.isNotEmpty) {
    result = _splice(
      result,
      importInsertOffset,
      '${addedImports.join('\n')}\n',
    );
  }

  // Normalize the whole file (the repo's formatter engine, same as the
  // template generator) so the edited source is format-clean.
  final formatted = DartFormatter(
    languageVersion: DartFormatter.latestLanguageVersion,
  ).format(result);
  return (content: formatted, addedImports: addedImports);
}

/// The entity class declaration named [className]: the `$`-prefixed archetype
/// class first, the bare class as a fallback. `null` when the unit declares
/// neither (the caller turns that into "Could not find class definition").
ast.ClassDeclaration? _findEntityClass(
  ast.CompilationUnit unit,
  String className,
) {
  // The entity is the `$`-prefixed archetype (e.g. `$Foo` for entity `Foo`).
  // A bare (non-`$`) class with the same name is NOT the entity — matching
  // it would silently edit a non-archetype class (issue #1456 regression:
  // `addFields('other')` on bare `class Other {}` must be a clean failure,
  // not a silent edit). Pre-existing runtime test pins this.
  for (final declaration in unit.declarations) {
    if (declaration is! ast.ClassDeclaration) continue;
    // analyzer 14: the name lives on `namePart.typeName` (a Token), not a
    // legacy `Identifier.name`.
    final name = declaration.namePart.typeName.lexeme;
    if (name == '\$$className') return declaration;
  }
  return null;
}

/// The names of every member declared directly in [body] — getters, methods,
/// fields and constructors — for the duplicate-field check.
Set<String> _classMemberNames(ast.ClassBody body) {
  final names = <String>{};
  for (final member in body.members) {
    switch (member) {
      case ast.MethodDeclaration(:final name):
        names.add(name.lexeme);
      case ast.FieldDeclaration(:final fields):
        for (final variable in fields.variables) {
          names.add(variable.name.lexeme);
        }
      case ast.ConstructorDeclaration(:final name):
        // Unnamed constructors have a null name; they cannot collide with a
        // field, so skip them.
        names.add(name?.lexeme ?? '');
      default:
        break;
    }
  }
  return names;
}

/// The offset at which new imports are inserted: after the last import
/// directive when the file has one, otherwise before the `part` directive
/// (imports must precede it), otherwise offset 0.
///
/// analyzer 14 exposes directives through `CompilationUnit.directives`.
int _importInsertionOffset(ast.CompilationUnit unit) {
  ast.ImportDirective? lastImport;
  ast.PartDirective? part;
  for (final directive in unit.directives) {
    if (directive is ast.ImportDirective) {
      lastImport = directive;
    } else if (directive is ast.PartDirective && part == null) {
      part = directive;
    }
  }
  if (lastImport != null) return lastImport.end;
  if (part != null) return part.offset;
  return 0;
}

final RegExp _importDirectiveRegex = RegExp(
  r"""^\s*import\s+['"]([^'"]*)['"]\s*;?\s*$""",
);

/// The URI a full `import '<uri>';` directive refers to, or `null` when the
/// string is not a plain single-quoted import.
String? _importUriOf(String directive) {
  final match = _importDirectiveRegex.firstMatch(directive);
  return match?.group(1);
}

String _splice(String source, int offset, String text) =>
    source.substring(0, offset) + text + source.substring(offset);

/// The name of [member] for the duplicate/removal lookups, or '' when it
/// has none usable as a field name (an unnamed constructor).
String _memberName(ast.ClassMember member) {
  return switch (member) {
    ast.MethodDeclaration(:final name) => name.lexeme,
    ast.FieldDeclaration(:final fields) when fields.variables.isNotEmpty =>
      fields.variables.first.name.lexeme,
    ast.ConstructorDeclaration(:final name) => name?.lexeme ?? '',
    _ => '',
  };
}

/// The getters declared directly in [body], read back as [FieldDefinition]s
/// (name + return type) so a command can merge an existing class's members —
/// e.g. the common fields of a union when appending a variant. The standalone
/// annotations on a getter are not re-read (the merge is name+type), which is
/// fine for the union-common-field case; the variant's own fields carry their
/// flags from the CLI input.
List<FieldDefinition> _classGetters(ast.ClassBody body) {
  final fields = <FieldDefinition>[];
  for (final member in body.members) {
    if (member is ast.MethodDeclaration && member.isGetter) {
      final typeSource = member.returnType?.toSource() ?? 'dynamic';
      final nullable = typeSource.endsWith('?');
      fields.add(
        FieldDefinition(
          name: member.name.lexeme,
          type: nullable
              ? typeSource.substring(0, typeSource.length - 1)
              : typeSource,
          nullable: nullable,
        ),
      );
    }
  }
  return fields;
}

/// Removes [member] from [source] by its exact AST range, extending to
/// cover the member's indentation and one adjacent newline so no stray blank
/// line or over-indented fragment is left; the caller formats the result.
/// Positions come from the AST, so a member with doc comments is removed
/// whole.
String _removeMemberText(String source, ast.ClassMember member) {
  final start = member.offset;
  final end = member.end;
  var removeStart = start;
  var removeEnd = end;
  // Extend left over the member's indentation when it starts its own line.
  final lineStart = _lineStart(source, start);
  if (source.substring(lineStart, start).trim().isEmpty) {
    removeStart = lineStart;
  }
  // Extend right over one trailing newline.
  if (end < source.length && source[end] == '\n') {
    removeEnd = end + 1;
  }
  // Pure range removal (NOT the insert-at-offset `_splice`, which would
  // duplicate the tail — issue #1456 removal correctness).
  return source.substring(0, removeStart) + source.substring(removeEnd);
}

int _lineStart(String source, int offset) {
  final i = source.lastIndexOf('\n', offset - 1);
  return i < 0 ? 0 : i + 1;
}

/// The names of every top-level class in [unit], for duplicate-variant checks.
Set<String> _topLevelClassNames(ast.CompilationUnit unit) {
  return {
    for (final declaration in unit.declarations)
      if (declaration is ast.ClassDeclaration)
        declaration.namePart.typeName.lexeme,
  };
}

/// Whether [uri] is an import the resolver owns and therefore prunable when no
/// remaining field needs it: a relative sibling/enum path or the zuraffa_core
/// umbrella. `package:` imports the resolver does not manage (third-party
/// types) are never pruned — dropping one could break the file.
bool _isManagedImport(String? uri) {
  if (uri == null) return false;
  if (uri == 'package:zuraffa_core/zuraffa_core.dart') return true;
  return uri.startsWith('../');
}

/// Recomputes the file's import block for [fields] and returns the new
/// source: adds the imports the remaining fields need and prunes the
/// resolver-owned imports (relative sibling/enum paths and the umbrella) that
/// are no longer referenced. Unmanaged `package:` imports are preserved, so
/// removing a field never drops a third-party import the file still needs.
String _rewriteImports(
  String source,
  String className,
  List<FieldDefinition> fields,
  ImportResolver resolver,
) {
  final unit = parseString(content: source).unit;
  final existing = <ast.ImportDirective>[
    for (final d in unit.directives)
      if (d is ast.ImportDirective) d,
  ];
  final needed = resolver.resolveImports(className, fields).toSet();
  final neededUris = needed.map(_importUriOf).whereType<String>().toSet();

  final kept = <String>[];
  final keptUris = <String>{};
  for (final directive in existing) {
    final text = source.substring(directive.offset, directive.end);
    final uri = _importUriOf(text);
    // Compare by URI, not by full text: the resolver canonicalizes quote
    // style, so a double-quoted import the remaining fields still need must
    // not be re-added, and one no field needs must be pruned regardless of
    // quote style (issue #1456 import pruning).
    if (_isManagedImport(uri) && !neededUris.contains(uri)) {
      // pruned: a managed import no remaining field needs
    } else {
      kept.add(text);
      if (uri != null) keptUris.add(uri);
    }
  }
  final missing =
      needed.where((i) => !keptUris.contains(_importUriOf(i))).toList()..sort();

  if (existing.isEmpty) {
    final insertOffset = _importInsertionOffset(unit);
    return missing.isEmpty
        ? source
        : _splice(source, insertOffset, '${missing.join('\n')}\n');
  }

  // Replace the contiguous import block (first import offset .. last import
  // end); the `part` directive and declarations after it are untouched.
  // (Range replacement — not the insert-at-offset `_splice`, which would
  // duplicate the tail.)
  final newBlock = [...kept, ...missing].join('\n');
  return source.substring(0, existing.first.offset) +
      newBlock +
      source.substring(existing.last.end);
}

String _formatClassName(String name) {
  final n = name.replaceAll('\$', '');
  final parts = n.split(RegExp(r'[_\s\-]+'));
  return parts
      .map((part) {
        if (part.isEmpty) return '';
        return part[0].toUpperCase() + part.substring(1);
      })
      .join('');
}

/// Dart reserved words — a member named after any of these would not compile.
const Set<String> _dartKeywords = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'base',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'covariant',
  'default',
  'deferred',
  'do',
  'dynamic',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'final',
  'finally',
  'for',
  'function',
  'get',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'late',
  'library',
  'mixin',
  'new',
  'null',
  'of',
  'on',
  'operator',
  'part',
  'required',
  'rethrow',
  'return',
  'sealed',
  'set',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'typedef',
  'var',
  'void',
  'when',
  'while',
  'with',
  'yield',
};

/// True when [name] can be used as a Dart identifier (valid characters and
/// not a reserved word).
bool _isValidDartIdentifier(String name) {
  if (name.isEmpty) return false;
  if (_dartKeywords.contains(name)) return false;
  return RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]*$').hasMatch(name);
}

String _toSnakeCase(String text) {
  final camel = _formatClassName(text);
  return camel.replaceAllMapped(RegExp(r'[A-Z]'), (match) {
    final char = match.group(0)!;
    final index = match.start;
    return (index == 0) ? char.toLowerCase() : '_${char.toLowerCase()}';
  });
}
