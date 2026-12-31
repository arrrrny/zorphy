import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart' as ast;
import 'package:path/path.dart' as p;

import '../models/entity_config.dart';
import '../../utils/naming_utils.dart';

/// Configuration for the "umbrella" — the generated barrel (e.g.
/// `package:zuraffa_core/zuraffa_core.dart`) that supplies `$-prefixed`
/// archetype field types with no local entity directory (issue #1421).
///
/// The umbrella TYPE SET is not hardcoded: by default it is discovered by
/// scanning the installed umbrella package's `lib/` (through the package
/// config), so it stays correct as the umbrella adds archetypes. An explicit
/// [types] set, a different [packageName]/[barrelUri], or a
/// [packageConfigPath] override is the optional config hook (issue #1456,
/// criterion 4). When the umbrella is not installed and no explicit types
/// are given, the set is empty and a `$` type with no sibling is treated as
/// a local forward reference (the review-#1422 safe direction).
class UmbrellaConfig {
  /// The umbrella package name (default `zuraffa_core`).
  final String packageName;

  /// The barrel import URI. When null, derived as
  /// `package:<packageName>/<packageName>.dart` (the zuraffa_core barrel).
  final String? barrelUri;

  /// An explicit umbrella type set. When non-null it is used verbatim and
  /// the installed package is NOT scanned (the escape hatch for a project
  /// whose umbrella is not resolvable from a package config).
  final Set<String>? types;

  const UmbrellaConfig({
    this.packageName = 'zuraffa_core',
    this.barrelUri,
    this.types,
  });

  /// The barrel import URI actually emitted for [packageName].
  String get effectiveBarrelUri =>
      barrelUri ?? 'package:$packageName/$packageName.dart';

  /// The default zuraffa_core umbrella (types discovered by scanning the
  /// installed package).
  static const UmbrellaConfig zuraffaCore = UmbrellaConfig();
}

/// Cache of scanned umbrella roots: absolute package root -> its top-level
/// type names. Keeps the per-process scan to one pass per distinct umbrella.
final Map<String, Set<String>> _scannedUmbrellaRoots = <String, Set<String>>{};

/// The package config that supplies umbrella package roots: [explicit] when
/// it exists, else the `.dart_tool/package_config.json` next to the cwd (the
/// project root when the CLI runs in a project), else `null`.
String? _resolvePackageConfigPath(String? explicit) {
  if (explicit != null && File(explicit).existsSync()) return explicit;
  final cwdConfig = p.join(
    Directory.current.path,
    '.dart_tool',
    'package_config.json',
  );
  return File(cwdConfig).existsSync() ? cwdConfig : null;
}

/// The absolute package root of [packageName] from the package config, or
/// `null` when the umbrella is not installed/resolvable. `rootUri` in the
/// package config is relative to the config file's directory.
String? _umbrellaRoot(String packageName, String? packageConfigPath) {
  final configPath = _resolvePackageConfigPath(packageConfigPath);
  if (configPath == null) return null;
  Map<String, dynamic>? config;
  try {
    config =
        jsonDecode(File(configPath).readAsStringSync()) as Map<String, dynamic>;
  } on Object catch (_) {
    return null;
  }
  final packages = config['packages'];
  if (packages is! List) return null;
  for (final entry in packages) {
    if (entry is! Map) continue;
    if (entry['name'] != packageName) continue;
    final rootUri = entry['rootUri']?.toString();
    if (rootUri == null) return null;
    // Resolve rootUri as a URI relative to the package-config file URI, then
    // to a filesystem path — an absolute `file:///` rootUri is not a
    // filesystem path (review of #1497, #19). Relative roots
    // (`../zuraffa_core`) still resolve against the config file.
    final resolved = Uri.file(p.absolute(configPath))
        .resolve(rootUri)
        .toFilePath();
    return p.canonicalize(resolved);
  }
  return null;
}

/// Every `.dart` file under [dir], recursively.
Iterable<String> _dartFiles(String dir) sync* {
  final d = Directory(dir);
  if (!d.existsSync()) return;
  for (final entity in d.listSync(followLinks: false)) {
    if (entity is File && entity.path.endsWith('.dart')) {
      yield entity.path;
    } else if (entity is Directory) {
      yield* _dartFiles(entity.path);
    }
  }
}

/// The top-level type names (classes, mixins) declared in [root]/lib,
/// via the analyzer (syntax parse only — no semantic resolution needed).
/// Files that do not parse are skipped; the umbrella is generated, valid
/// code. Enums are not auto-discovered (analyzer 14 does not expose
/// `EnumDeclaration.name`); pass them via an explicit
/// [UmbrellaConfig.types] override.
Set<String> _scanUmbrellaTypes(String root) {
  final cached = _scannedUmbrellaRoots[root];
  if (cached != null) return cached;
  final libDir = p.join(root, 'lib');
  final types = <String>{};
  if (!Directory(libDir).existsSync()) return types;
  for (final file in _dartFiles(libDir)) {
    final String content;
    try {
      content = File(file).readAsStringSync();
    } on Object catch (_) {
      continue;
    }
    // Disable diagnostic throwing so a syntactically invalid umbrella file is
    // skipped by the error check instead of throwing before it (review of
    // #1497, #20).
    final parsed = parseString(content: content, throwIfDiagnostics: false);
    if (parsed.errors.any((e) => e.severity.name == 'error')) continue;
    for (final declaration in parsed.unit.declarations) {
      // analyzer 14: class/mixin names are reachable; EnumDeclaration.name is
      // not exposed on the public AST, so enums are not auto-discovered —
      // pass them via an explicit UmbrellaConfig.types override.
      final String? name;
      if (declaration is ast.ClassDeclaration) {
        name = declaration.namePart.typeName.lexeme;
      } else if (declaration is ast.MixinDeclaration) {
        name = declaration.name.lexeme;
      } else {
        name = null;
      }
      if (name != null) types.add(name);
    }
  }
  _scannedUmbrellaRoots[root] = types;
  return types;
}

/// The umbrella type set for [config]: the explicit [UmbrellaConfig.types]
/// when given, else the types discovered by scanning the installed umbrella
/// package (empty when it is not installed — no hardcode).
Set<String> resolveUmbrellaTypes(
  UmbrellaConfig config, {
  String? packageConfigPath,
}) {
  final explicit = config.types;
  if (explicit != null) return explicit;
  final root = _umbrellaRoot(config.packageName, packageConfigPath);
  if (root == null) return const <String>{};
  return _scanUmbrellaTypes(root);
}

/// Resolves imports for entity files
class ImportResolver {
  final String baseOutputDir;

  /// The umbrella config — the optional config hook (issue #1456,
  /// criterion 4). Defaults to zuraffa_core with types discovered by
  /// scanning the installed package.
  final UmbrellaConfig umbrella;

  /// The package config used to locate the umbrella package; when null the
  /// cwd `.dart_tool/package_config.json` is used (see
  /// `_resolvePackageConfigPath`).
  final String? packageConfigPath;

  ImportResolver({
    required this.baseOutputDir,
    this.umbrella = UmbrellaConfig.zuraffaCore,
    this.packageConfigPath,
  });

  /// The umbrella type set for this resolver — the explicit override, or
  /// the data-driven scan of the installed umbrella package (empty when it
  /// is not installed; there is no hardcoded type list).
  late final Set<String> _umbrellaTypes = resolveUmbrellaTypes(
    umbrella,
    packageConfigPath: packageConfigPath,
  );

  /// Whether [cleanTypeRef] (no `$` prefix) is umbrella-provided.
  bool _isUmbrellaType(String cleanTypeRef) =>
      _umbrellaTypes.contains(cleanTypeRef);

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
          } else if (_isUmbrellaType(cleanTypeRef)) {
            // A KNOWN zuraffa_core archetype with no local sibling is
            // umbrella-provided; the barrel supplies it (issue #1421).
            imports.add("import '${umbrella.effectiveBarrelUri}';");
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

    if (fields.any(
      (f) => NamingUtils.extractTypeReferences(f.type).contains('Uint8List'),
    )) {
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
          } else if (_isUmbrellaType(cleanTypeRef)) {
            // A KNOWN zuraffa_core archetype with no local sibling is
            // umbrella-provided; the barrel supplies it (issue #1421).
            imports.add("import '${umbrella.effectiveBarrelUri}';");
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

    if (fields.any(
      (f) => NamingUtils.extractTypeReferences(f.type).contains('Uint8List'),
    )) {
      imports.add("import 'dart:typed_data';");
    }

    return imports;
  }
}
