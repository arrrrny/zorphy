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
          // import) or umbrella-provided (e.g. `$ZfaMoney` from the
          // zuraffa_core barrel, which has no local entity directory).
          // Emitting a relative import for the umbrella case produced a
          // broken path in every regenerated host (issue #1421) — the
          // umbrella barrel provides the type instead.
          if (Directory(potentialEntityPath).existsSync()) {
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          } else {
            imports.add(_zuraffaCoreUmbrellaImport);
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
          // Same umbrella rule as resolveImports: a `$`-prefixed type with
          // no local sibling directory is umbrella-provided (issue #1421),
          // not a local sibling — the dead `r'\$'` branch that used to
          // shadow it is gone.
          if (Directory(potentialEntityPath).existsSync()) {
            imports.add("import '../$typeSnakeName/$typeSnakeName.dart';");
          } else {
            imports.add(_zuraffaCoreUmbrellaImport);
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

    return imports;
  }
}
