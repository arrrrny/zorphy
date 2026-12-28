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
