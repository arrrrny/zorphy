import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart' as ast;
import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'models/entity_config.dart';
import 'services/field_normalizer.dart';
import 'services/import_resolver.dart';
import 'generators/entity_template_generator.dart';

part 'entity_creator/creation_helpers.dart';
part 'entity_creator/enum_helpers.dart';
part 'entity_creator/field_helpers.dart';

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

/// Main orchestrator for creating Zorphy entities
class EntityCreator {
  final String baseOutputDir;

  /// Optional umbrella config override (issue #1456, criterion 4). When
  /// null, the project pubspec's `zorphy.umbrella` (if any) is used, else
  /// the default zuraffa_core umbrella with types discovered by scanning
  /// the installed package (no hardcoded type list).
  final UmbrellaConfig? umbrella;

  /// Optional package config used to locate the umbrella package; when
  /// null it is derived from the project root (or the cwd default inside
  /// the resolver).
  final String? packageConfigPath;

  EntityCreator({String? baseOutputDir, this.umbrella, this.packageConfigPath})
    : baseOutputDir = baseOutputDir ?? 'lib/src/domain/entities';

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
    } catch (_) {
      return null;
    }
  }

  /// The consumer's LOCKED `zuraffa_core` version for the package owning
  /// [baseOutputDir], read from its `pubspec.lock`, or `null` when the package
  /// root has no lock naming it.
  ///
  /// Drives the scaffold's annotation-import gate (arrrrny/zuraffa_codegen#2004):
  /// from zuraffa_core dev.68 the umbrella re-exports the zorro surface, so the
  /// host scaffold imports the umbrella instead of the redundant direct
  /// annotation package. A null/absent lock answers `null` and keeps the direct
  /// import — the shape that compiled before the re-export.
  String? get coreVersion => _lockedCoreVersionOf(baseOutputDir);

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

  /// Resolve an on-disk output dir to the package-relative form the
  /// template generator needs for the v3 shared-part URI (see
  /// `_packageRelativeOutputDir` in `entity_creator/creation_helpers.dart`).
  static String packageRelativeOutputDir(String? outputDir) =>
      _packageRelativeOutputDir(outputDir);

  /// The consumer's LOCKED `zuraffa_core` version for the package owning
  /// [dir]. The effective output dir can name a different package than
  /// [baseOutputDir] for programmatic callers, and the annotation gate must
  /// read the lock of the package the scaffold is actually written for.
  String? _lockedCoreVersionOf(String dir) {
    final root = _packageRootOf(dir);
    return root == null ? null : lockedZuraffaCoreVersion(root);
  }

  /// Create an entity and return the result
  /// Create an entity from [config].
  Future<EntityResult> create(EntityConfig config) => _createImpl(config);

  Future<EnumResult> createEnum(EnumConfig config) async {
    try {
      final effectiveOutputDir = config.outputDir ?? baseOutputDir;
      final enumsDir = p.join(effectiveOutputDir, 'enums');

      final specs = <Spec>[
        Code(
          '// Auto-generated by Zorphy\n'
          '// Generated at: ${DateTime.now().toIso8601String()}\n',
        ),
      ];

      // Normalize every value into a (member, wire) pair. Supports explicit
      // "member:wire" syntax; otherwise the value is both the Dart member name
      // and the JSON wire value. Dart-reserved words (e.g. `as`, `is`) are
      // auto-escaped with a trailing `_` (zuraffa#306).
      final pairs = <(String, String)>[];
      for (final raw in config.values) {
        final value = raw.trim();
        if (value.isEmpty) continue;
        var member = value;
        String? wire;
        final colonIdx = value.indexOf(':');
        if (colonIdx > 0) {
          member = value.substring(0, colonIdx).trim();
          wire = value.substring(colonIdx + 1).trim();
        }
        if (wire == null || wire.isEmpty) wire = member;
        if (!_isValidDartIdentifier(member)) {
          member = '${member}_';
        }
        pairs.add((member, wire));
      }

      final needsJsonValue = pairs.any((p) => p.$1 != p.$2);
      if (needsJsonValue) {
        specs.add(
          Directive.import('package:json_annotation/json_annotation.dart'),
        );
      }
      specs.add(
        Enum((enumBuilder) {
          enumBuilder.name = config.className;
          for (final (member, wire) in pairs) {
            enumBuilder.values.add(
              EnumValue((value) {
                value.name = member;
                if (wire != member) {
                  value.annotations.add(
                    refer('JsonValue').call([literal(wire)]),
                  );
                }
              }),
            );
          }
        }),
      );

      final filePath = p.join(enumsDir, '${config.snakeName}.dart');
      final content = EntityTemplateGenerator.emitLibrary(specs);

      if (!config.dryRun) {
        await Directory(enumsDir).create(recursive: true);
        await File(filePath).writeAsString(content);
        await _updateEnumIndexFile(enumsDir);
      }

      return EnumResult(
        enumName: config.className,
        filePath: filePath,
        content: content,
        created: true,
      );
    } on ArgumentError catch (e, st) {
      // Invalid user input is a failure result, not a crash.
      return EnumResult.failure(e.toString(), stackTrace: st.toString());
    } on Exception catch (e, st) {
      // I/O and generation failures.
      return EnumResult.failure(e.toString(), stackTrace: st.toString());
    }
  }

  /// Add fields to an existing entity
  Future<EntityResult> addFields(
    String entityName,
    List<FieldDefinition> newFields, {
    String? outputDir,
    bool dryRun = false,
  }) async {
    try {
      final effectiveOutputDir = outputDir ?? baseOutputDir;
      final normalizer = FieldNormalizer(baseOutputDir: effectiveOutputDir);

      final className = _formatClassName(entityName);
      final snakeName = _toSnakeCase(className);
      final entityDir = p.join(effectiveOutputDir, snakeName);
      final filePath = p.join(entityDir, '$snakeName.dart');
      final file = File(filePath);

      if (!file.existsSync()) {
        return EntityResult.failure('Entity not found at $filePath');
      }

      final content = await file.readAsString();
      final normalizedFields = newFields
          .map((f) => normalizer.normalizeField(f))
          .toList();

      final importResolver = ImportResolver(
        baseOutputDir: effectiveOutputDir,
        umbrella: _effectiveUmbrellaFor(effectiveOutputDir),
        packageConfigPath: _effectivePackageConfigPathFor(effectiveOutputDir),
      );
      final inserted = _insertFields(
        content,
        className,
        normalizedFields,
        importResolver,
      );

      if (!dryRun) {
        await file.writeAsString(inserted.content);
      }

      return EntityResult(
        className: className,
        filePath: filePath,
        content: inserted.content,
        imports: inserted.addedImports,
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

  /// Remove a field from an existing entity (issue #1456, `zorphy remove-field`).
  ///
  /// AST-based: the exact member is removed by position (not a regex), the
  /// remaining getters drive an import-block recompute that prunes only the
  /// resolver-owned imports the field no longer needs (never a third-party
  /// `package:` import), and the result is formatted. A missing field or
  /// entity is a clean failure.
  Future<EntityResult> removeField(
    String entityName,
    String fieldName, {
    String? outputDir,
    bool dryRun = false,
  }) async {
    try {
      final effectiveOutputDir = outputDir ?? baseOutputDir;
      final className = _formatClassName(entityName);
      final snakeName = _toSnakeCase(className);
      final filePath = p.join(effectiveOutputDir, snakeName, '$snakeName.dart');
      final file = File(filePath);
      if (!file.existsSync()) {
        return EntityResult.failure('Entity not found at $filePath');
      }

      final content = await file.readAsString();
      final unit = parseString(content: content).unit;
      final target = _findEntityClass(unit, className);
      if (target == null) {
        return EntityResult.failure('Could not find class definition');
      }

      ast.ClassMember? member;
      ast.FieldDeclaration? multiVarDeclaration;
      ast.VariableDeclaration? targetVariable;
      for (final candidate in target.body.members) {
        if (candidate is ast.FieldDeclaration &&
            candidate.fields.variables.length > 1) {
          // A multi-variable declaration: remove ONLY the requested variable
          // (review of #1497, #11 — never delete an unrequested field).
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
          continue; // the requested name is not in this declaration
        }
        if (_memberName(candidate) == fieldName) {
          member = candidate;
          break;
        }
      }
      if (member == null && multiVarDeclaration == null) {
        return EntityResult.failure(
          'Field "$fieldName" not found on $className',
        );
      }

      final withoutMember = multiVarDeclaration != null
          ? _removeVariableFromFieldDeclaration(
              content,
              multiVarDeclaration,
              targetVariable!,
            )
          : _removeMemberText(content, member!);
      // Prune the imports the remaining library no longer references — decided
      // from the WHOLE remaining file (review of #1497, #12/#13/#14). No
      // imports are added: a removal never creates a new import need.
      final remainingUnit = parseString(content: withoutMember).unit;
      final remainingTarget = _findEntityClass(remainingUnit, className);
      final remaining = remainingTarget == null
          ? const <FieldDefinition>[]
          : _classGetters(remainingTarget.body);
      final rewritten = _rewriteImports(withoutMember);
      final formatted = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      ).format(rewritten);

      if (!dryRun) {
        await file.writeAsString(formatted);
      }
      return EntityResult(
        className: className,
        filePath: filePath,
        content: formatted,
        fields: remaining,
        created: true,
      );
    } on ArgumentError catch (e, st) {
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    } on Exception catch (e, st) {
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    }
  }

  /// Add a variant to an existing union (issue #1456, `zorphy add-variant`).
  ///
  /// Appends the variant class (`\$Name implements \$Union`, final fields +
  /// const constructor) and its redirecting factory on the union, both
  /// emitted by the same generator path `create --variant` uses, then formats.
  /// A duplicate variant name is a clean failure.
  Future<EntityResult> addVariant(
    String unionName,
    UnionVariantDefinition variant, {
    String? outputDir,
    bool dryRun = false,
  }) async {
    try {
      final effectiveOutputDir = outputDir ?? baseOutputDir;
      final className = _formatClassName(unionName);
      final snakeName = _toSnakeCase(className);
      final filePath = p.join(effectiveOutputDir, snakeName, '$snakeName.dart');
      final file = File(filePath);
      if (!file.existsSync()) {
        return EntityResult.failure('Entity not found at $filePath');
      }

      final content = await file.readAsString();
      final unit = parseString(content: content).unit;
      final target = _findEntityClass(unit, className);
      if (target == null) {
        return EntityResult.failure('Could not find class definition');
      }

      final variantClassName = _formatClassName(variant.name);
      if (_topLevelClassNames(unit).contains('\$$variantClassName') ||
          _topLevelClassNames(unit).contains(variantClassName)) {
        return EntityResult.failure(
          'Variant "$variantClassName" already exists in $className',
        );
      }

      // Review of #1497, #4: the class-name check is not enough — a union can
      // already carry a factory with the variant's factory name
      // (`factory $Result.none() = $NoContent;` with no `$None` class), and
      // generating another would be a duplicate constructor. Reject an
      // existing constructor with that factory name before generating.
      final factoryName = variant.factoryName;
      for (final member in target.body.members) {
        if (member is ast.ConstructorDeclaration &&
            member.name?.lexeme == factoryName) {
          return EntityResult.failure(
            'A constructor "$factoryName" already exists on $className',
          );
        }
      }

      // The union's common fields, read from its getters, feed the same merge
      // the create path uses (variant wins a name clash).
      final commonFields = _classGetters(target.body);

      // Review of #1497, #5: the variant fields must go through the same
      // FieldNormalizer + ImportResolver pipeline as creation, and the imports
      // they need must be added to the union library while preserving its
      // existing imports.
      final normalizer = FieldNormalizer(baseOutputDir: effectiveOutputDir);
      final normalizedVariant = UnionVariantDefinition(
        name: variant.name,
        fields: variant.fields.map((f) => normalizer.normalizeField(f)).toList(),
      );
      final resolver = ImportResolver(
        baseOutputDir: effectiveOutputDir,
        umbrella: _effectiveUmbrellaFor(effectiveOutputDir),
        packageConfigPath: _effectivePackageConfigPathFor(effectiveOutputDir),
      );
      final neededImports = resolver
          .resolveImports(className, [
            ...commonFields,
            ...normalizedVariant.fields,
          ])
          .toList();
      final existingUris = <String>{};
      for (final directive in unit.directives) {
        if (directive is ast.ImportDirective) {
          final uri = _importUriOf(
            content.substring(directive.offset, directive.end),
          );
          if (uri != null) existingUris.add(uri);
        }
      }
      final newImportLines = <String>[
        for (final i in neededImports)
          if (_importUriOf(i) != null && !existingUris.contains(_importUriOf(i)!)) i,
      ]..sort();

      final rootConfig = EntityConfig(
        name: className,
        fields: commonFields,
        archetype: ZorphyArchetype.union,
      );

      final variantSource = EntityTemplateGenerator.generateUnionVariantSource(
        rootConfig,
        normalizedVariant,
      );
      final factorySource = EntityTemplateGenerator.generateUnionFactory(
        rootConfig,
        normalizedVariant,
      );

      // Insert the factory into the union class: after the last existing
      // factory, or at the start of the body when it has none. For an EMPTY
      // body the offset is the opening brace — insert after it so the factory
      // lands INSIDE the body (review of #1497, #6).
      final body = target.body;
      ast.ConstructorDeclaration? lastFactory;
      for (final member in body.members) {
        if (member is ast.ConstructorDeclaration &&
            member.factoryKeyword != null) {
          lastFactory = member;
        }
      }
      final factoryOffset = lastFactory?.end ??
          (body.members.isEmpty ? body.offset + 1 : body.members.first.offset);
      var result = _splice(content, factoryOffset, '\n$factorySource');
      // Append the variant class after the factory.
      result = _splice(result, result.length, '\n$variantSource\n');
      // Add the imports the variant needs, after the existing imports (the
      // import region is above the class edits, so this offset is still
      // valid), preserving the union's existing imports (review #1497, #5).
      if (newImportLines.isNotEmpty) {
        final importOffset = _importInsertionOffset(unit);
        result =
            _splice(result, importOffset, '${newImportLines.join('\n')}\n');
      }
      final formatted = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      ).format(result);

      if (!dryRun) {
        await file.writeAsString(formatted);
      }
      return EntityResult(
        className: className,
        filePath: filePath,
        content: formatted,
        fields: [...commonFields, ...normalizedVariant.fields],
        created: true,
      );
    } on ArgumentError catch (e, st) {
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    } on Exception catch (e, st) {
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    }
  }

  /// Add an `@ZorphyIndex` annotation to an existing entity (issue #1456,
  /// `zorphy add-index`). The annotation is spliced after the class's existing
  /// annotations (or before its modifiers) using the generator's index
  /// emission, then the file is formatted. An index with the same components
  /// already present is a clean failure.
  Future<EntityResult> addIndex(
    String entityName,
    IndexDefinition index, {
    String? outputDir,
    bool dryRun = false,
  }) async {
    try {
      final effectiveOutputDir = outputDir ?? baseOutputDir;
      final className = _formatClassName(entityName);
      final snakeName = _toSnakeCase(className);
      final filePath = p.join(effectiveOutputDir, snakeName, '$snakeName.dart');
      final file = File(filePath);
      if (!file.existsSync()) {
        return EntityResult.failure('Entity not found at $filePath');
      }

      final content = await file.readAsString();
      final unit = parseString(content: content).unit;
      final target = _findEntityClass(unit, className);
      if (target == null) {
        return EntityResult.failure('Could not find class definition');
      }

      final newAnnotation = EntityTemplateGenerator.generateIndexAnnotation(
        index,
      );
      // Duplicate check: an existing @ZorphyIndex carrying the same ordered
      // components and uniqueness is a no-op error, not a duplicate —
      // compared structurally (review of #1497, #7: a substring compare
      // treated `#sku` as matching `#skuCode` and `unique:true` as matching
      // `unique: true`).
      final newComponents = index.paths ?? index.fields;
      for (final annotation in target.metadata) {
        final source = content.substring(annotation.offset, annotation.end);
        if (!source.contains('ZorphyIndex')) continue;
        final parsed = _parseIndexAnnotation(source);
        if (parsed == null) continue;
        if (_sameComponentList(parsed.components, newComponents) &&
            parsed.unique == index.unique) {
          return EntityResult.failure(
            'An identical @ZorphyIndex already exists on $className',
          );
        }
      }

      // Insert after the last existing annotation, or before the modifiers /
      // class keyword when the class has none (analyzer 14: metadata, not
      // annotations; target.offset is the first annotation/modifier/keyword).
      final int insertOffset = target.metadata.isEmpty
          ? target.offset
          : target.metadata.last.end;
      final merged = _splice(content, insertOffset, '\n$newAnnotation');
      final formatted = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      ).format(merged);

      if (!dryRun) {
        await file.writeAsString(formatted);
      }
      return EntityResult(
        className: className,
        filePath: filePath,
        content: formatted,
        created: true,
      );
    } on ArgumentError catch (e, st) {
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    } on Exception catch (e, st) {
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    }
  }

  /// Generate subtypes for a sealed class (inline in same file)
  Future<List<SubtypeResult>> generateInlineSubtypes(
    EntityConfig parentConfig,
    Map<String, List<FieldDefinition>> subtypeFields,
  ) async {
    final results = <SubtypeResult>[];

    for (final subtype in parentConfig.explicitSubtypes) {
      final className = _formatClassName(subtype);
      final fields = subtypeFields[subtype] ?? [];

      final content = EntityTemplateGenerator.generateInlineSubtype(
        className,
        parentConfig.className,
        parentConfig.isSealed,
        fields,
        parentConfig,
      );

      results.add(
        SubtypeResult(
          className: className,
          filePath: '',
          content: content,
          fields: fields,
        ),
      );
    }

    return results;
  }

  /// Generate subtypes as separate files
  Future<List<EntityResult>> generateSubtypeFiles(
    EntityConfig parentConfig,
    Map<String, List<FieldDefinition>> subtypeFields, {
    String? coreVersion,
  }) async {
    final results = <EntityResult>[];
    final effectiveOutputDir = parentConfig.outputDir ?? baseOutputDir;
    final resolver = ImportResolver(
      baseOutputDir: effectiveOutputDir,
      umbrella: _effectiveUmbrellaFor(effectiveOutputDir),
      packageConfigPath: _effectivePackageConfigPathFor(effectiveOutputDir),
    );

    for (final subtype in parentConfig.explicitSubtypes) {
      final spec = parseSubtypeSpec(subtype);
      final rawName = spec.name.trim().replaceAll(RegExp(r'^\$+'), '');
      final wireValue = spec.wireValue;
      final className = _formatClassName(rawName);
      final snakeName = _toSnakeCase(className);
      final fields = subtypeFields[subtype] ?? subtypeFields[rawName] ?? [];

      final subtypeConfig = EntityConfig(
        name: className,
        outputDir: packageRelativeOutputDir(effectiveOutputDir),
        fields: fields,
        generateJson: parentConfig.generateJson,
        generateCopyWithFn: parentConfig.generateCopyWithFn,
        generateCompareTo: parentConfig.generateCompareTo,
        generateFilter: parentConfig.generateFilter,
        dryRun: parentConfig.dryRun,
        subtypeWireValue: wireValue,
      );

      final imports = resolver.resolveSubtypeImports(
        className,
        parentConfig.className,
        fields,
      );

      imports.add(
        "import '../${parentConfig.snakeName}/${parentConfig.snakeName}.dart';",
      );

      final content = EntityTemplateGenerator.generateSubtype(
        parentConfig,
        subtypeConfig,
        parentConfig.className,
        parentConfig.isSealed,
        imports.toList(),
        coreVersion: coreVersion,
      );

      final entityDir = p.join(effectiveOutputDir, snakeName);
      final filePath = p.join(entityDir, '$snakeName.dart');

      if (!parentConfig.dryRun) {
        await Directory(entityDir).create(recursive: true);
        await File(filePath).writeAsString(content);
      }

      results.add(
        EntityResult(
          className: className,
          filePath: filePath,
          content: content,
          fields: fields,
          created: true,
        ),
      );
    }

    return results;
  }

  /// Split a `Name:wireValue` subtype spec at the FIRST colon only — the wire
  /// value itself may contain colons (e.g. "Product:urn:product" → name
  /// "Product", value "urn:product").
  static ({String name, String? wireValue}) parseSubtypeSpec(String subtype) {
    final separator = subtype.indexOf(':');
    if (separator < 0) return (name: subtype, wireValue: null);
    return (
      name: subtype.substring(0, separator),
      wireValue: subtype.substring(separator + 1).trim(),
    );
  }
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
  final buf = StringBuffer();
  var depth = 0;
  var inQuote = false;
  for (var i = 0; i < source.length; i++) {
    final c = source[i];
    if (inQuote) {
      buf.write(c);
      if (c == r'\') {
        if (i + 1 < source.length) buf.write(source[++i]);
      } else if (c == '"') {
        inQuote = false;
      }
      continue;
    }
    switch (c) {
      case '"':
        inQuote = true;
        buf.write(c);
      case '[':
        depth++;
        buf.write(c);
      case ']':
        depth--;
        buf.write(c);
      case ',':
        if (depth == 0) {
          parts.add(buf.toString().trim());
          buf.clear();
        } else {
          buf.write(c);
        }
      default:
        buf.write(c);
    }
  }
  if (inQuote || depth != 0) return null;
  if (buf.isNotEmpty || parts.isNotEmpty) parts.add(buf.toString().trim());
  return parts;
}

bool _isQuoted(String s) =>
    s.length >= 2 &&
    ((s.startsWith('"') && s.endsWith('"')) ||
        (s.startsWith("'") && s.endsWith("'")));

String _unquote(String s) => s.substring(1, s.length - 1);

/// Ordered list equality for two component lists (components cannot contain
/// the separator; no package:collection dependency).
bool _sameComponentList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
