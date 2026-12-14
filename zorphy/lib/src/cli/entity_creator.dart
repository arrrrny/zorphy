import 'dart:io';

import 'package:code_builder/code_builder.dart';
import 'package:path/path.dart' as p;

import 'models/entity_config.dart';
import 'services/field_normalizer.dart';
import 'services/import_resolver.dart';
import 'generators/entity_template_generator.dart';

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

  EntityCreator({String? baseOutputDir})
    : baseOutputDir = baseOutputDir ?? 'lib/src/domain/entities';

  /// Resolve an on-disk output dir to the package-relative form the
  /// template generator needs for the v3 shared-part URI.
  ///
  /// Filesystem probing lives here at the call site, where the real output
  /// path is known, so `EntityTemplateGenerator` stays a pure function of
  /// its inputs. Relative dirs pass through; an absolute dir is resolved
  /// against the NEAREST ancestor (or itself) holding a `pubspec.yaml` —
  /// that is the package root, and the package-relative dir is what the
  /// shared-part URI needs. The last-`lib`-segment rebase is only a
  /// fallback for a directory no package claims: searching for the package
  /// root first keeps a `lib` directory ABOVE the package root (e.g.
  /// `/tmp/lib/app/pubspec.yaml` with output `/tmp/lib/app/domain/entities`)
  /// from being mistaken for the package's own `lib`.
  static String packageRelativeOutputDir(String? outputDir) {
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

  /// Create an entity and return the result
  Future<EntityResult> create(EntityConfig config) async {
    try {
      final effectiveOutputDir = config.outputDir ?? baseOutputDir;
      _validateConfig(config);
      final normalizer = FieldNormalizer(baseOutputDir: effectiveOutputDir);
      final resolver = ImportResolver(baseOutputDir: effectiveOutputDir);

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
        outputDir: packageRelativeOutputDir(effectiveOutputDir),
      );
      final content = EntityTemplateGenerator.generate(
        generatorConfig,
        imports.toList(),
      );

      final entityDir = p.join(effectiveOutputDir, normalizedConfig.snakeName);
      final filePath = p.join(entityDir, '${normalizedConfig.snakeName}.dart');

      if (!config.dryRun) {
        await Directory(entityDir).create(recursive: true);
        await File(filePath).writeAsString(content);

        if (normalizedConfig.generateSubtypes &&
            normalizedConfig.explicitSubtypes.isNotEmpty) {
          await generateSubtypeFiles(normalizedConfig, {});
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
    } catch (e, st) {
      return EntityResult.failure(e.toString(), stackTrace: st.toString());
    }
  }

  void _validateConfig(EntityConfig config) {
    if (config.effectiveArchetype == ZorphyArchetype.intent &&
        config.replaySafe == null) {
      throw ArgumentError(
        'Intent scaffolds require an explicit replaySafe value.',
      );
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

  /// Create an enum and return the result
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
    } catch (e, st) {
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

      final updatedContent = _insertFields(
        content,
        className,
        normalizedFields,
      );

      if (!dryRun) {
        await file.writeAsString(updatedContent);
      }

      return EntityResult(
        className: className,
        filePath: filePath,
        content: updatedContent,
        fields: normalizedFields,
        created: true,
      );
    } catch (e, st) {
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
      final subtypeName = subtype.replaceAll('\$', '');
      final className = _formatClassName(subtypeName);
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
    Map<String, List<FieldDefinition>> subtypeFields,
  ) async {
    final results = <EntityResult>[];
    final effectiveOutputDir = parentConfig.outputDir ?? baseOutputDir;
    final resolver = ImportResolver(baseOutputDir: effectiveOutputDir);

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

  Future<void> _updateEnumIndexFile(String enumsDir) async {
    final indexFile = File(p.join(enumsDir, 'index.dart'));
    final allEnums = <String>[];

    await for (final entity in Directory(enumsDir).list()) {
      if (entity is File &&
          entity.path.endsWith('.dart') &&
          !entity.path.contains('index.dart')) {
        final enumName = p.basenameWithoutExtension(entity.path);
        allEnums.add(enumName);
      }
    }

    allEnums.sort();

    final specs = <Spec>[
      Code(
        '// Auto-generated enum barrel file\n'
        '// Exports all enums for easy importing\n'
        '// Generated at: ${DateTime.now().toIso8601String()}\n',
      ),
      for (final enumName in allEnums) Directive.export('$enumName.dart'),
    ];
    await indexFile.writeAsString(
      EntityTemplateGenerator.emitLibrary(specs, name: 'enums'),
    );
  }

  String _insertFields(
    String content,
    String className,
    List<FieldDefinition> fields,
  ) {
    // Allow an optional `extends` / `implements` clause between the class name
    // and the body brace — a scaffold created with `extends:` emits
    // `abstract class $Admin implements $User {`, which the old `name\s*{`
    // pattern rejected with "Could not find class definition".
    final classPattern = RegExp(
      r'abstract class \$+' + className + r'\b[^{]*\{',
    );
    final classMatch = classPattern.firstMatch(content);

    if (classMatch == null) {
      throw Exception('Could not find class definition');
    }

    final lastFieldPattern = RegExp(r'^\s*\S+\s+get\s+\w+;', multiLine: true);
    final allMatches = lastFieldPattern.allMatches(content).toList();

    int insertPosition;
    if (allMatches.isEmpty) {
      final openBrace = content.indexOf('{', classMatch.end);
      insertPosition = openBrace < 0 ? classMatch.end : openBrace + 1;
    } else {
      insertPosition = allMatches.last.end;
    }

    if (fields.isEmpty) return content;

    final fieldInsertions = EntityTemplateGenerator.generateFieldInsertions(
      fields,
    );
    return content.substring(0, insertPosition) +
        '\n$fieldInsertions' +
        content.substring(insertPosition);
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
  static const Set<String> _dartKeywords = {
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
  static bool _isValidDartIdentifier(String name) {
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
}
