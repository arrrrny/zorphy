part of '../entity_creator.dart';

/// The class-name formatter `NamingUtils.toPascalCase` is too aggressive for
/// nested entity names: `_formatClassName` PascalCases each separator-delimited
/// segment but preserves the `/` and `.` path separators a nested entity name
/// carries (#1558), so `a/b.my_thing` formats to `A/b.MyThing`.
String _formatClassName(String name) {
  final n = name.replaceAll(r'$', '');
  final parts = n.split(RegExp(r'[_\s\-]+'));
  return parts
      .map((part) {
        if (part.isEmpty) return '';
        return part[0].toUpperCase() + part.substring(1);
      })
      .join('');
}

void _validateConfig(EntityConfig config) {
  if (config.effectiveArchetype == ZorphyArchetype.intent &&
      config.replaySafe == null) {
    throw ArgumentError(
      'Intent scaffolds require an explicit replaySafe value.',
    );
  }

  // The emitted class name becomes the Dart identifier and the snake file/dir
  // name under the output root. `_formatClassName` preserves `/` and `.`, so a
  // name carrying them would survive into the path and write outside it
  // (issue #1558). Require the emitted class name to be a valid Dart
  // identifier: that rejects every `/`/`..` segment while still letting
  // `_formatClassName` normalize its separators (dashes/spaces/underscores)
  // as before. The same rule applies to every explicit subtype — parsed at the
  // first colon, with the wire value after it not treated as a path.
  if (!_isValidDartIdentifier(_formatClassName(config.name))) {
    throw ArgumentError(
      'Invalid entity name: ${config.name} — the generated class name must be '
      'a Dart identifier (no "/" or "..").',
    );
  }
  for (final subtype in config.explicitSubtypes) {
    final spec = EntityCreator.parseSubtypeSpec(subtype);
    final rawName = spec.name.trim().replaceAll(RegExp(r'^\$+'), '');
    if (!_isValidDartIdentifier(_formatClassName(rawName))) {
      throw ArgumentError(
        'Invalid subtype name: $subtype — each explicit subtype must generate '
        'a valid Dart class name (no "/" or "..").',
      );
    }
  }

  if (config.effectiveArchetype == ZorphyArchetype.entity) {
    final keyFields = config.principalKeyFields;
    if (keyFields.isEmpty) {
      throw ArgumentError(
        'An entity needs at least one principal key field '
        '(e.g. --principal-key id, or --principal-key sellerId,sku).',
      );
    }
    // Every COMPONENT is an emitted field name, so each must be a valid Dart
    // identifier — a composite key never relaxes that (issue #843).
    for (final key in keyFields) {
      if (!_isValidDartIdentifier(key)) {
        throw ArgumentError('Invalid principal key: $key');
      }
    }
  }
  // `--index` only means something on an entity: the annotation is emitted
  // for that archetype alone, so accepting it elsewhere would scaffold the
  // index fields with no `@ZorphyIndex` and lose the declaration silently.
  // Each component is an emitted field name too, so it must be a valid Dart
  // identifier (issue #996).
  if (config.indexes.isNotEmpty) {
    if (config.effectiveArchetype != ZorphyArchetype.entity) {
      throw ArgumentError(
        '--index is only supported for entity archetypes '
        '(got ${config.effectiveArchetype.name}).',
      );
    }
    for (final index in config.indexes) {
      for (final component in index.fields) {
        if (!_isValidDartIdentifier(component)) {
          throw ArgumentError('Invalid index component: $component');
        }
      }
    }
  }
  if (config.effectiveArchetype == ZorphyArchetype.union &&
      config.variants.isEmpty) {
    throw ArgumentError('Union scaffolds require at least one --variant.');
  }
  // Reserve the union root name: a variant whose class name equals the root
  // would emit `$Result` twice in the same library (duplicate definition).
  final names = <String>{config.className};
  for (final variant in config.variants) {
    if (!_isValidDartIdentifier(variant.className)) {
      throw ArgumentError('Invalid union variant name: ${variant.name}');
    }
    // The factory name is emitted verbatim (`factory $Result.default()`), so
    // a reserved keyword such as `default` would not compile.
    if (!_isValidDartIdentifier(variant.factoryName)) {
      throw ArgumentError(
        'Invalid union variant factory name: ${variant.factoryName}',
      );
    }
    if (!names.add(variant.className)) {
      throw ArgumentError('Duplicate union variant: ${variant.className}');
    }
  }
}

extension _EntityCreatorCreation on EntityCreator {
  Future<EntityResult> _createImpl(EntityConfig config) async {
    try {
      final effectiveOutputDir = config.outputDir ?? baseOutputDir;
      // The gate reads the lock of the effective output package — for a
      // programmatic caller that can differ from baseOutputDir.
      final effectiveCoreVersion = _lockedCoreVersionOf(effectiveOutputDir);
      _validateConfig(config);
      final normalizer = FieldNormalizer(baseOutputDir: effectiveOutputDir);
      final resolver = ImportResolver(
        baseOutputDir: effectiveOutputDir,
        umbrella: _effectiveUmbrellaFor(effectiveOutputDir),
        packageConfigPath: _effectivePackageConfigPathFor(effectiveOutputDir),
      );

      final normalizedFields = config.fields
          .map((f) => normalizer.normalizeField(f))
          .toList();
      final normalizedVariants = config.variants
          .map(
            (variant) => UnionVariantDefinition(
              name: variant.name,
              fields: variant.fields
                  .map((f) => normalizer.normalizeField(f))
                  .toList(),
            ),
          )
          .toList();

      final normalizedConfig = config.copyWith(
        fields: normalizedFields,
        variants: normalizedVariants,
      );

      final imports = resolver.resolveImports(
        normalizedConfig.className,
        [
          ...normalizedFields,
          for (final variant in normalizedVariants) ...variant.fields,
        ],
        extendsInterface: normalizedConfig.extendsInterface,
        explicitSubtypes: normalizedConfig.explicitSubtypes,
        generateSubtypes: normalizedConfig.generateSubtypes,
        isSealed: normalizedConfig.isSealed,
      );

      final generatorConfig = normalizedConfig.copyWith(
        outputDir: EntityCreator.packageRelativeOutputDir(effectiveOutputDir),
      );
      final content = EntityTemplateGenerator.generate(
        generatorConfig,
        imports.toList(),
        coreVersion: effectiveCoreVersion,
      );

      final entityDir = p.join(effectiveOutputDir, normalizedConfig.snakeName);
      final filePath = p.join(entityDir, '${normalizedConfig.snakeName}.dart');

      if (!config.dryRun) {
        await Directory(entityDir).create(recursive: true);
        await File(filePath).writeAsString(content);

        if (normalizedConfig.generateSubtypes &&
            normalizedConfig.explicitSubtypes.isNotEmpty) {
          await generateSubtypeFiles(
            normalizedConfig,
            {},
            coreVersion: effectiveCoreVersion,
          );
        }
      }

      return EntityResult(
        className: normalizedConfig.className,
        filePath: filePath,
        content: content,
        imports: imports.toList(),
        fields: normalizedFields,
        created: true,
      );
    } on ArgumentError catch (e, st) {
      // Invalid user input is a failure result, not a crash.
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    } on Exception catch (e, st) {
      // I/O and generation failures.
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    }
  }
}

/// Resolve an on-disk output dir to the package-relative form the template
/// generator needs for the v3 shared-part URI.
///
/// Filesystem probing lives here at the call site, where the real output path
/// is known, so `EntityTemplateGenerator` stays a pure function of its inputs.
/// Relative dirs pass through; an absolute dir is resolved against the NEAREST
/// ancestor (or itself) holding a `pubspec.yaml` — that is the package root,
/// and the package-relative dir is what the shared-part URI needs. The
/// last-`lib`-segment rebase is only a fallback for a directory no package
/// claims: searching for the package root first keeps a `lib` directory ABOVE
/// the package root (e.g. `/tmp/lib/app/pubspec.yaml` with output
/// `/tmp/lib/app/domain/entities`) from being mistaken for the package's own
/// `lib`.
String _packageRelativeOutputDir(String? outputDir) {
  final path = (outputDir ?? 'lib/src/domain/entities').replaceAll(r'\', '/');
  if (!p.posix.isAbsolute(path) && !RegExp(r'^[A-Za-z]:').hasMatch(path)) {
    return path;
  }
  final normalized = p.posix.normalize(path);
  final below = <String>[];
  var dir = Directory(normalized);
  while (true) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync()) {
      return p.posix.joinAll(below);
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break; // no package claims this path
    below.insert(0, p.posix.basename(dir.path));
    dir = parent;
  }
  final segments = p.posix.split(normalized);
  final libIndex = segments.lastIndexOf('lib');
  if (libIndex == -1) return '';
  return p.posix.joinAll(segments.sublist(libIndex));
}

/// `SubtypeResult` — part of the `entity_creator.dart` library.
/// Result for subtype generation
class SubtypeResult {
  final String className;
  final String filePath;
  final String content;
  final List<FieldDefinition> fields;

  const SubtypeResult({
    required this.className,
    required this.filePath,
    required this.content,
    required this.fields,
  });
}

/// Output-dir/umbrella configuration helpers for [EntityCreator].
extension _EntityCreatorConfig on EntityCreator {
  /// The effective umbrella config for an output dir: the explicit override,
  /// else the project pubspec's `zorphy.umbrella` for THAT dir, else the
  /// default zuraffa_core umbrella. The implicit config is resolved from the
  /// effective output package, not [baseOutputDir] (review of #1497, #8);
  /// an explicit constructor override still wins.
  UmbrellaConfig _effectiveUmbrellaFor(String dir) =>
      umbrella ?? _pubspecUmbrellaFor(dir) ?? UmbrellaConfig.zuraffaCore;

  /// The effective package config path for an output dir: the explicit
  /// override, else that dir's package root `.dart_tool/package_config.json`,
  /// else null (the resolver falls back to the cwd default). (review #1497,
  /// #8 — the implicit config belongs to the effective output package, not
  /// [baseOutputDir].)
  String? _effectivePackageConfigPathFor(String dir) {
    if (packageConfigPath != null) return packageConfigPath;
    final root = _packageRootOf(dir);
    if (root == null) return null;
    final config = p.join(root, '.dart_tool', 'package_config.json');
    return File(config).existsSync() ? config : null;
  }

  /// The optional `zorphy.umbrella` section of the package owning [dir], or
  /// null when absent/unreadable — the opt-in config hook, resolved for the
  /// package that actually owns [dir] (review of #1497, #8).
  UmbrellaConfig? _pubspecUmbrellaFor(String dir) {
    final root = _packageRootOf(dir);
    if (root == null) return null;
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return null;
    try {
      final doc = loadYaml(pubspec.readAsStringSync());
      if (doc is! Map) return null;
      final section = doc['zorphy'];
      if (section is! Map) return null;
      final umbrella = section['umbrella'];
      if (umbrella is! Map) return null;
      final types = umbrella['types'];
      return UmbrellaConfig(
        packageName: umbrella['package']?.toString() ?? 'zuraffa_core',
        barrelUri: umbrella['barrel']?.toString(),
        types: types is List ? types.map((e) => e.toString()).toSet() : null,
      );
    } on Object catch (_) {
      return null;
    }
  }

  /// The nearest ancestor of [dir] (or itself) holding a `pubspec.yaml` — the
  /// package root — or `null` when none claims the path.
  String? _packageRootOf(String dir) {
    // Resolve to absolute BEFORE walking: a relative dir must be anchored at
    // the cwd, or the walk stops at "." and never sees a package root above
    // it (a relative output from a package subdirectory would report no lock).
    var current = Directory(p.posix.normalize(p.absolute(dir)));
    while (true) {
      if (File(p.join(current.path, 'pubspec.yaml')).existsSync()) {
        return current.path;
      }
      final parent = current.parent;
      if (parent.path == current.path) return null;
      current = parent;
    }
  }

  /// The consumer's LOCKED `zuraffa_core` version for the package owning
  /// [dir]. The effective output dir can name a different package than
  /// [baseOutputDir] for programmatic callers, and the annotation gate must
  /// read the lock of the package the scaffold is actually written for.
  String? _lockedCoreVersionOf(String dir) {
    final root = _packageRootOf(dir);
    return root == null ? null : lockedZuraffaCoreVersion(root);
  }
}

/// The import lines a union variant still needs added to its union library.
List<String> _unionVariantImportLines(
  String content,
  ast.CompilationUnit unit,
  List<String> neededImports,
) {
  final existingUris = <String>{};
  for (final directive in unit.directives) {
    if (directive is ast.ImportDirective) {
      final uri = _importUriOf(
        content.substring(directive.offset, directive.end),
      );
      if (uri != null) existingUris.add(uri);
    }
  }
  return <String>[
    for (final i in neededImports)
      if (_importUriOf(i) != null && !existingUris.contains(_importUriOf(i)!))
        i,
  ]..sort();
}

/// Insert a union variant factory + class into [content] and add the imports
/// [newImportLines] need; returns the formatted source.
String _spliceUnionVariant(
  String content,
  ast.CompilationUnit unit,
  ast.ClassDeclaration target,
  String factorySource,
  String variantSource,
  List<String> newImportLines,
) {
  // Insert the factory into the union class: after the last existing
  // factory, or at the start of the body when it has none. For an EMPTY
  // body the offset is the opening brace — insert after it so the factory
  // lands INSIDE the body (review of #1497, #6).
  final body = target.body;
  ast.ConstructorDeclaration? lastFactory;
  for (final member in body.members) {
    if (member is ast.ConstructorDeclaration && member.factoryKeyword != null) {
      lastFactory = member;
    }
  }
  final factoryOffset =
      lastFactory?.end ??
      (body.members.isEmpty ? body.offset + 1 : body.members.first.offset);
  var result = _splice(content, factoryOffset, '\n$factorySource');
  // Append the variant class after the factory.
  result = _splice(result, result.length, '\n$variantSource\n');
  // Add the imports the variant needs, after the existing imports (the
  // import region is above the class edits, so this offset is still
  // valid), preserving the union's existing imports (review #1497, #5).
  if (newImportLines.isNotEmpty) {
    final importOffset = _importInsertionOffset(unit);
    result = _splice(result, importOffset, '${newImportLines.join('\n')}\n');
  }
  return DartFormatter(languageVersion: DartFormatter.latestLanguageVersion)
      .format(result);
}

/// Parses an `@ZorphyIndex(...)` annotation source into its ordered
/// components and uniqueness, structurally (review of #1497, #7). Returns
/// null when [annotationSource] is not a parseable index annotation. The
/// inner text is parsed as a function-call argument list so symbol literals
/// (`#a`), string lists (`['a.b']`) and the named `unique:` argument all
/// resolve; a substring compare treated `#sku` as matching `#skuCode` and
/// `unique:true` as matching `unique: true`.
({List<String> components, bool unique})? _parseIndexAnnotation(
  String annotationSource,
) {
  final open = annotationSource.indexOf('(');
  final close = annotationSource.lastIndexOf(')');
  if (open < 0 || close <= open) return null;
  final inner = annotationSource.substring(open + 1, close).trim();
  if (inner.isEmpty) return null;
  final parts = _splitTopLevel(inner);
  if (parts == null) return null;
  final components = <String>[];
  var unique = false;
  for (final part in parts) {
    if (part.startsWith('unique:')) {
      final v = part.substring('unique:'.length).trim();
      if (v == 'true') {
        unique = true;
      } else if (v == 'false') {
        unique = false;
      } else {
        return null;
      }
    } else if (part.startsWith('#')) {
      components.add(part.substring(1).trim());
    } else if (part.startsWith('[')) {
      if (!part.endsWith(']')) return null;
      final items = _splitTopLevel(part.substring(1, part.length - 1));
      if (items == null) return null;
      for (final e in items) {
        if (e.startsWith('#')) {
          components.add(e.substring(1).trim());
        } else if (_isQuoted(e)) {
          components.add(_unquote(e));
        } else {
          return null;
        }
      }
    } else if (_isQuoted(part)) {
      components.add(_unquote(part));
    } else {
      return null;
    }
  }
  return (components: components, unique: unique);
}

/// Splits [source] on top-level commas (respecting `[...]` groups and quoted
/// strings); null when brackets are unbalanced or a quote is open.
List<String>? _splitTopLevel(String source) {
  final parts = <String>[];
  var start = 0;
  var depth = 0;
  var inQuote = false;
  for (var i = 0; i < source.length; i++) {
    final c = source[i];
    if (inQuote) {
      if (c == r'\') {
        if (i + 1 < source.length) i++;
      } else if (c == '"') {
        inQuote = false;
      }
      continue;
    }
    if (c == '"') {
      inQuote = true;
    } else if (c == '[') {
      depth++;
    } else if (c == ']') {
      depth--;
    } else if (c == ',' && depth == 0) {
      parts.add(source.substring(start, i).trim());
      start = i + 1;
    }
  }
  if (inQuote || depth != 0) return null;
  if (source.length > start || parts.isNotEmpty) {
    parts.add(source.substring(start).trim());
  }
  return parts;
}

/// Ordered list equality for two component lists (components cannot contain
/// the separator; no package:collection dependency).
bool _sameComponentList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Finds the member a `removeField` targets: a whole member matched by name, or
/// the one variable of a multi-variable declaration (review of #1497, #11).
({
  ast.ClassMember? member,
  ast.FieldDeclaration? multiVarDeclaration,
  ast.VariableDeclaration? targetVariable,
})
_findMemberToRemove(ast.ClassDeclaration target, String fieldName) {
  ast.ClassMember? member;
  ast.FieldDeclaration? multiVarDeclaration;
  ast.VariableDeclaration? targetVariable;
  for (final candidate in target.body.members) {
    if (candidate is ast.FieldDeclaration &&
        candidate.fields.variables.length > 1) {
      ast.VariableDeclaration? hit;
      for (final v in candidate.fields.variables) {
        if (v.name.lexeme == fieldName) {
          hit = v;
          break;
        }
      }
      if (hit != null) {
        multiVarDeclaration = candidate;
        targetVariable = hit;
        break;
      }
      continue;
    }
    if (_memberName(candidate) == fieldName) {
      member = candidate;
      break;
    }
  }
  return (
    member: member,
    multiVarDeclaration: multiVarDeclaration,
    targetVariable: targetVariable,
  );
}
