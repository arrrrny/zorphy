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
import '../json_to_entity/engine.dart';
import '../utils/naming_utils.dart';

part 'entity_creator/creation_helpers.dart';
part 'entity_creator/enum_helpers.dart';
part 'entity_creator/field_helpers.dart';
part 'entity_creator/entity_generation.dart';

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

  /// Resolve an on-disk output dir to the package-relative form the
  /// template generator needs for the v3 shared-part URI (see
  /// `_packageRelativeOutputDir` in `entity_creator/creation_helpers.dart`).
  static String packageRelativeOutputDir(String? outputDir) =>
      _packageRelativeOutputDir(outputDir);

  /// Create an entity and return the result
  /// Create an entity from [config].
  Future<EntityResult> create(EntityConfig config) => _createImpl(config);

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

      final className = NamingUtils.toPascalCase(entityName);
      final snakeName = NamingUtils.toSnakeCase(className);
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
      final className = NamingUtils.toPascalCase(entityName);
      final snakeName = NamingUtils.toSnakeCase(className);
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

      final found = _findMemberToRemove(target, fieldName);
      final member = found.member;
      final multiVarDeclaration = found.multiVarDeclaration;
      final targetVariable = found.targetVariable;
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
      // Reuse the single parse above: the remaining getters are the target
      // class's getters minus the removed member, so the re-parse of
      // `withoutMember` that recomputed the same list is dropped (#1595).
      // Filter out the getters only when the SELECTED member was the getter:
      // when a setter named the same was removed (it can appear first), the
      // getter survives in the text and must survive this list too (review of
      // #1595).
      final selectedGetter = member is ast.MethodDeclaration && member.isGetter;
      final remaining = selectedGetter
          ? _classGetters(target.body)
                .where((field) => field.name != fieldName)
                .toList()
          : _classGetters(target.body).toList();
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
      final className = NamingUtils.toPascalCase(unionName);
      final snakeName = NamingUtils.toSnakeCase(className);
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

      final variantClassName = NamingUtils.toPascalCase(variant.name);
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
        fields: variant.fields
            .map((f) => normalizer.normalizeField(f))
            .toList(),
      );
      final resolver = ImportResolver(
        baseOutputDir: effectiveOutputDir,
        umbrella: _effectiveUmbrellaFor(effectiveOutputDir),
        packageConfigPath: _effectivePackageConfigPathFor(effectiveOutputDir),
      );
      final neededImports = resolver.resolveImports(className, [
        ...commonFields,
        ...normalizedVariant.fields,
      ]).toList();
      final newImportLines = _unionVariantImportLines(
        content,
        unit,
        neededImports,
      );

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

      final formatted = _spliceUnionVariant(
        content,
        unit,
        target,
        factorySource,
        variantSource,
        newImportLines,
      );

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
      final className = NamingUtils.toPascalCase(entityName);
      final snakeName = NamingUtils.toSnakeCase(className);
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

  /// Create an enum (logic in `entity_generation.dart`): normalizes values into
  /// (member, wire) pairs and emits the enum library.
  Future<EnumResult> createEnum(EnumConfig config) =>
      _createEnum(config, baseOutputDir);

  /// Generate subtypes for a sealed class as in-memory sources (logic in
  /// `entity_generation.dart`).
  Future<List<SubtypeResult>> generateInlineSubtypes(
    EntityConfig parentConfig,
    Map<String, List<FieldDefinition>> subtypeFields,
  ) => _generateInlineSubtypes(parentConfig, subtypeFields);

  /// Generate subtypes as separate files (logic in
  /// `entity_generation.dart`).
  Future<List<EntityResult>> generateSubtypeFiles(
    EntityConfig parentConfig,
    Map<String, List<FieldDefinition>> subtypeFields, {
    String? coreVersion,
  }) => _generateSubtypeFiles(
    parentConfig,
    subtypeFields,
    coreVersion: coreVersion,
    creator: this,
  );
}
