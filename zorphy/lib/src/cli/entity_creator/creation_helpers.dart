part of '../entity_creator.dart';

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
        umbrella: this._effectiveUmbrellaFor(effectiveOutputDir),
        packageConfigPath: this._effectivePackageConfigPathFor(effectiveOutputDir),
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
