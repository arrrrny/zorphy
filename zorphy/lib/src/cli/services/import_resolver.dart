import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/entity_config.dart';
import '../../utils/naming_utils.dart';

/// The full import of the zuraffa_core umbrella barrel. A `$`-prefixed field
/// type with no local zorro sibling directory is umbrella-provided (e.g.
/// `ZfaMoney` from zuraffa_core), so it is imported from here instead of a
/// relative sibling path that does not exist (issue #1421). Same URI as
/// `entity_template_generator.zuraffaCoreBarrelUri`.
const String _zuraffaCoreUmbrellaImport =
    "import 'package:zuraffa_core/zuraffa_core.dart';";

/// The zorphy archetype types that `zuraffa_core` itself supplies (its
/// generated archetypes; `zuraffa_core` 8.0.0-dev.69-.70, stable across that
/// range). A `$`-prefixed type with no local sibling directory is umbrella -
/// and gets the umbrella import - only when it is one of these. Any OTHER
/// `$`-prefixed type with no sibling is a LOCAL forward reference (an entity
/// created later, `field_normalizer` #308): a missing directory does not
/// make it umbrella-provided, so it keeps its relative import, which resolves
/// once the sibling is written. Umbrella-ing every no-directory `$`-type
/// broke exactly that forward-reference workflow (review of #1422).
///
/// Extend this set when `zuraffa_core` adds an archetype; a type not listed
/// here and not on disk is treated as a local forward reference.
const Set<String> _zuraffaCoreEntityTypes = {
  'ZfaAppVersionPolicy',
  'ZfaBackgroundSchedule',
  'ZfaDiBootstrapDescriptor',
  'ZfaDiffReport',
  'ZfaDiffRow',
  'ZfaFeatureFlag',
  'ZfaFlightRecord',
  'ZfaFuzzCase',
  'ZfaFuzzOutcome',
  'ZfaFuzzRejection',
  'ZfaFuzzReport',
  'ZfaFxRate',
  'ZfaIdempotencyRecord',
  'ZfaIncidentBundle',
  'ZfaLayerSpec',
  'ZfaLeakReport',
  'ZfaMarketContext',
  'ZfaMoney',
  'ZfaMutantRow',
  'ZfaOutboxEntry',
  'ZfaPersistenceDescriptor',
  'ZfaPersistenceDescriptorWireCodecs',
  'ZfaPluginContract',
  'ZfaPoolStats',
  'ZfaPrincipal',
  'ZfaProofReport',
  'ZfaProofSuiteReport',
  'ZfaReplayDeclaringIntent',
  'ZfaRecoveryPolicy',
  'ZfaRecoveryPolicyWireCodecs',
  'ZfaRoute',
  'ZfaRouteState',
  'ZfaSingletonPolicy',
  'ZfaSingletonPolicyWireCodecs',
  'ZfaTaskCheckpoint',
  'ZfaTaskRecord',
  'ZfaTaskRecoveryOutcome',
  'ZfaTestingContract',
  'ZfaWalRecord',
  'ZfaWidgetBridgeDescriptor',
};

/// Resolves imports for entity files
class ImportResolver {
  final String baseOutputDir;

  ImportResolver({required this.baseOutputDir});

  /// Resolve all imports needed for the given fields
  Set<String> resolveImports(
    String className,
    List<FieldDefinition> fields, {
    String? extendsInterface,
    List<String>? explicitSubtypes,
    bool generateSubtypes = false,
    bool isSealed = false,
  }) {
    final imports = <String>{};
    bool needsEnumImport = false;

    for (final field in fields) {
      // External types (`!Type` marker): the import is normally provided by
      // the user. BUT if the referenced type is a sibling Zorphy entity on
      // disk, resolve the relative import automatically — otherwise the
      // generated file references an unresolved identifier (analyzer error,
      // json_serializable InvalidType). Cross-entity references are the
      // primary use of `!Type`, and the sibling almost always exists.
      final typeRefs = NamingUtils.extractTypeReferences(field.type);

      for (final typeRef in typeRefs) {
        if (NamingUtils.isPrimitiveType(typeRef)) continue;

        final cleanTypeRef = typeRef.replaceAll(RegExp(r'^\$+'), '');
        if (cleanTypeRef == className) continue;

        final typeSnakeName = NamingUtils.toSnakeCase(cleanTypeRef);
        final potentialEntityPath = p.join(baseOutputDir, typeSnakeName);

        if (field.isExternal) {
          // External type that IS a local sibling entity: import it.
          if (Directory(potentialEntityPath).existsSync()) {
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          }
          // Truly external types stay user-imported.
        } else if (typeRef.startsWith(r'$')) {
          // A `$`-prefixed type is either a local zorro sibling (relative
          // import) or a known zuraffa_core archetype with no directory
          // (umbrella import, issue #1421). Any other `$`-prefixed type with
          // no directory is a LOCAL forward reference (created later, #308)
          // and keeps its relative import — a missing directory does not
          // make it umbrella-provided (review of #1422).
          if (Directory(potentialEntityPath).existsSync()) {
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          } else if (_zuraffaCoreEntityTypes.contains(cleanTypeRef)) {
            // A KNOWN zuraffa_core archetype with no local sibling is
            // umbrella-provided; the barrel supplies it (issue #1421).
            imports.add(_zuraffaCoreUmbrellaImport);
          } else {
            // Any other `$`-prefixed type with no sibling is a LOCAL forward
            // reference (an entity created later, #308): a missing directory
            // does not make it umbrella-provided, so preserve the relative
            // import, which resolves once the sibling is written (review of
            // #1422).
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          }
        } else if (Directory(potentialEntityPath).existsSync()) {
          imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
        } else {
          needsEnumImport = true;
        }
      }
    }

    if (needsEnumImport) {
      imports.add("import '../enums/index.dart';");
    }

    if (extendsInterface != null) {
      final cleanExtends = extendsInterface.replaceAll(RegExp(r'^\$+'), '');
      if (cleanExtends != className) {
        final extendsSnakeName = NamingUtils.toSnakeCase(cleanExtends);
        imports.add("import '../$extendsSnakeName/$extendsSnakeName.dart';");
      }
    }

    if (explicitSubtypes != null) {
      for (final subtype in explicitSubtypes) {
        final cleanSubtype = subtype
            .replaceAll(RegExp(r'^\$+'), '')
            .split(':')
            .first;
        if (cleanSubtype != className) {
          if (!(generateSubtypes && isSealed)) {
            final subtypeSnakeName = NamingUtils.toSnakeCase(cleanSubtype);
            imports.add(
              "import '../$subtypeSnakeName/$subtypeSnakeName.dart';",
            );
          }
        }
      }
    }

    if (fields.any((f) => f.type.contains('Uint8List'))) {
      imports.add("import 'dart:typed_data';");
    }

    return imports;
  }

  /// Resolve imports for subtype fields
  Set<String> resolveSubtypeImports(
    String className,
    String parentClassName,
    List<FieldDefinition> fields,
  ) {
    final imports = <String>{};
    bool needsEnumImport = false;

    for (final field in fields) {
      // External types: import sibling entities on disk (cross-entity refs);
      // truly external types remain user-imported.
      final typeRefs = NamingUtils.extractTypeReferences(field.type);

      for (final typeRef in typeRefs) {
        if (NamingUtils.isPrimitiveType(typeRef)) continue;

        final cleanTypeRef = typeRef.replaceAll(RegExp(r'^\$+'), '');
        if (cleanTypeRef == className) continue;

        final typeSnakeName = NamingUtils.toSnakeCase(cleanTypeRef);
        final potentialEntityPath = p.join(baseOutputDir, typeSnakeName);

        if (field.isExternal) {
          // External type that IS a local sibling entity: import it.
          if (Directory(potentialEntityPath).existsSync()) {
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          }
          // Truly external types stay user-imported.
        } else if (typeRef.startsWith(r'$')) {
          // Same rule as resolveImports: a `$`-prefixed type with a local
          // sibling directory keeps the relative import; a KNOWN zuraffa_core
          // archetype with no directory gets the umbrella (issue #1421); any
          // other `$`-prefixed type with no directory is a LOCAL forward
          // reference that keeps the relative import (review of #1422). The
          // dead `r'\$'` branch that used to shadow the `$` branch is gone.
          if (Directory(potentialEntityPath).existsSync()) {
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          } else if (_zuraffaCoreEntityTypes.contains(cleanTypeRef)) {
            // A KNOWN zuraffa_core archetype with no local sibling is
            // umbrella-provided; the barrel supplies it (issue #1421).
            imports.add(_zuraffaCoreUmbrellaImport);
          } else {
            // Any other `$`-prefixed type with no sibling is a LOCAL forward
            // reference (an entity created later, #308): a missing directory
            // does not make it umbrella-provided, so preserve the relative
            // import, which resolves once the sibling is written (review of
            // #1422).
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          }
        } else if (Directory(potentialEntityPath).existsSync()) {
          imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
        } else {
          needsEnumImport = true;
        }
      }
    }

    if (needsEnumImport) {
      imports.add("import '../enums/index.dart';");
    }

    if (fields.any((f) => f.type.contains('Uint8List'))) {
      imports.add("import 'dart:typed_data';");
    }

    return imports;
  }
}
