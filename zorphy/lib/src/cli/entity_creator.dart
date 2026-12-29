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

  /// The effective umbrella config: the explicit override, else the project
  /// pubspec's `zorphy.umbrella`, else the default zuraffa_core umbrella
  /// (types discovered by scanning the installed package).
  UmbrellaConfig get _effectiveUmbrella {
    if (umbrella != null) return umbrella!;
    return _pubspecUmbrella() ?? UmbrellaConfig.zuraffaCore;
  }

  /// The effective package config path for the umbrella scan: the explicit
  /// override, else the project root's `.dart_tool/package_config.json`
  /// when present, else null (the resolver falls back to the cwd default).
  String? get _effectivePackageConfigPath {
    if (packageConfigPath != null) return packageConfigPath;
    final root = _packageRootOf(baseOutputDir);
    if (root == null) return null;
    final config = p.join(root, '.dart_tool', 'package_config.json');
    return File(config).existsSync() ? config : null;
  }

  /// The optional `zorphy.umbrella` section of the project pubspec, or null
  /// when absent/unreadable — the opt-in config hook.
  UmbrellaConfig? _pubspecUmbrella() {
    final root = _packageRootOf(baseOutputDir);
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
        umbrella: _effectiveUmbrella,
        packageConfigPath: _effectivePackageConfigPath,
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
      for (final candidate in target.body.members) {
        if (_memberName(candidate) == fieldName) {
          member = candidate;
          break;
        }
      }
      if (member == null) {
        return EntityResult.failure(
          'Field "$fieldName" not found on $className',
        );
      }

      final withoutMember = _removeMemberText(content, member);
      // Re-parse the reduced source and resolve imports for the getters that
      // remain, so the import block reflects exactly what is left.
      final remainingUnit = parseString(content: withoutMember).unit;
      final remainingTarget = _findEntityClass(remainingUnit, className);
      final remaining = remainingTarget == null
          ? const <FieldDefinition>[]
          : _classGetters(remainingTarget.body);
      final rewritten = _rewriteImports(
        withoutMember,
        className,
        remaining,
        ImportResolver(
          baseOutputDir: effectiveOutputDir,
          umbrella: _effectiveUmbrella,
          packageConfigPath: _effectivePackageConfigPath,
        ),
      );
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

      // The union's common fields, read from its getters, feed the same merge
      // the create path uses (variant wins a name clash).
      final commonFields = _classGetters(target.body);
      final rootConfig = EntityConfig(
        name: className,
        fields: commonFields,
        archetype: ZorphyArchetype.union,
      );

      final variantSource = EntityTemplateGenerator.generateUnionVariantSource(
        rootConfig,
        variant,
      );
      final factorySource = EntityTemplateGenerator.generateUnionFactory(
        rootConfig,
        variant,
      );

      // Insert the factory into the union class: after the last existing
      // factory, or at the start of the body when it has none.
      final body = target.body;
      ast.ConstructorDeclaration? lastFactory;
      for (final member in body.members) {
        if (member is ast.ConstructorDeclaration &&
            member.factoryKeyword != null) {
          lastFactory = member;
        }
      }
      final factoryOffset =
          lastFactory?.end ??
          (body.members.isEmpty ? body.offset : body.members.first.offset);
      final merged = _splice(content, factoryOffset, '\n$factorySource');
      final formatted = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      ).format('$merged\n$variantSource\n');

      if (!dryRun) {
        await file.writeAsString(formatted);
      }
      return EntityResult(
        className: className,
        filePath: filePath,
        content: formatted,
        fields: [...commonFields, ...variant.fields],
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
      final componentsSource = EntityTemplateGenerator.indexComponentsSource(
        index,
      );

      // Duplicate check: an existing @ZorphyIndex on the class carrying the
      // same components (and uniqueness) is a no-op error, not a duplicate.
      for (final annotation in target.metadata) {
        final source = content.substring(annotation.offset, annotation.end);
        if (source.contains('ZorphyIndex') &&
            source
                .replaceAll(' ', '')
                .contains(componentsSource.replaceAll(' ', '')) &&
            source.contains('unique: true') == index.unique) {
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
      umbrella: _effectiveUmbrella,
      packageConfigPath: _effectivePackageConfigPath,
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
