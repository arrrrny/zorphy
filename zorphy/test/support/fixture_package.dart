// Fixture-package harness for exercising the REAL `zorphySharedPartBuilder`
// end-to-end: a throwaway package (its own `.dart_tool/package_config.json`
// pointing at the real `zorphy_annotation`) with `lib/` and `test/` libraries,
// plus a resolver that maps each `AssetId` to its resolved `LibraryElement`.
//
// The flat temp-dir fixtures used elsewhere resolve libraries from file paths
// and cannot exercise the builder's package enumeration (`_packageGraph` globs
// the package `lib/` and resolves each file by `AssetId`), so the graph/path
// fixes need a real package layout. Lives under the zorphy package's test tree
// so `package:zorphy_annotation` resolves.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:package_config/package_config.dart';

/// A throwaway package with `lib/` and `test/` libraries, its resolved
/// libraries, and the minimal packageConfig the builder needs for root lookup.
class FixturePackage {
  FixturePackage({
    required this.dir,
    required this.packageName,
    required this.packageConfig,
    required this.resolver,
  });

  final Directory dir;
  final String packageName;
  final PackageConfig packageConfig;
  final FixturePackageResolver resolver;
}

/// A [Resolver] over a fixture package's already-resolved libraries, keyed by
/// `AssetId(packageName, lib-or-test-relative-path)`.
class FixturePackageResolver implements Resolver {
  FixturePackageResolver(this._byAssetId, this._byElement, this.packageName);

  final Map<AssetId, LibraryElement> _byAssetId;
  final Map<LibraryElement, AssetId> _byElement;
  final String packageName;

  @override
  Future<bool> isLibrary(AssetId assetId) async =>
      _byAssetId.containsKey(assetId);

  @override
  Stream<LibraryElement> get libraries async* {
    for (final library in _byAssetId.values) {
      yield library;
    }
  }

  @override
  Future<AstNode?> astNodeFor(
    Fragment fragment, {
    bool resolve = false,
  }) async => null;

  @override
  Future<CompilationUnit> compilationUnitFor(
    AssetId assetId, {
    bool allowSyntaxErrors = false,
  }) => throw UnimplementedError('compilationUnitFor');

  @override
  Future<LibraryElement> libraryFor(
    AssetId assetId, {
    bool allowSyntaxErrors = false,
  }) async => _byAssetId[assetId]!;

  @override
  Future<LibraryElement?> findLibraryByName(String libraryName) async => null;

  @override
  Future<AssetId> assetIdForElement(Element element) async {
    final assetId = _byElement[element];
    if (assetId != null) return assetId;
    throw StateError('element not in the fixture package: $element');
  }
}

Package _packageEntry(String name, String rootPath, String languageVersion) =>
    Package(
      name,
      Uri.file('$rootPath/'),
      packageUriRoot: Uri.file('$rootPath/lib/'),
      languageVersion: LanguageVersion.parse(languageVersion),
    );

/// Creates a fixture package at `[parent]/[packageName]` with the given
/// `lib/` and `test/` files (keyed by path relative to the package root, e.g.
/// `'lib/nodes.dart'`), resolves every library from one analysis session, and
/// returns the package plus its resolver.
///
/// The fixture lives under the zorphy package's test/ tree so the analyzer
/// walks up to zorphy's package_config and resolves `package:zorphy_annotation`
/// there; the builder gets a minimal packageConfig (just this package) for its
/// root lookup. (A self-written fixture package_config mis-resolves the
/// annotation — #1439 harness bug.)
///
/// [parent] must be under the zorphy package's test/ tree.
Future<FixturePackage> buildFixturePackage({
  required String parent,
  required String packageName,
  required Map<String, String> libFiles,
  Map<String, String> testFiles = const {},
}) async {
  final root = Directory('$parent/$packageName')..createSync(recursive: true);
  void write(String rel, String content) =>
      File('${root.path}/$rel').writeAsStringSync(content);

  for (final entry in libFiles.entries) {
    File('${root.path}/${entry.key}').parent.createSync(recursive: true);
    write(entry.key, entry.value);
  }
  for (final entry in testFiles.entries) {
    File('${root.path}/${entry.key}').parent.createSync(recursive: true);
    write(entry.key, entry.value);
  }

  // NOTE: the fixture does NOT get its own package_config.json. It lives under
  // the zorphy package's test/ tree so the analyzer walks up to zorphy's
  // package_config and resolves `package:zorphy_annotation` there (a
  // self-written config mis-resolves the annotation — #1439 harness bug).
  // The builder gets a MINIMAL packageConfig (just this package) for its root
  // lookup; library resolution uses the analyzer's walk-up config.

  // Resolve every lib/ and test/ library from one session (shared analysis
  // root, so the builder's per-session cache behaves as in a real build).
  final collection = AnalysisContextCollection(includedPaths: [root.path]);
  final byAssetId = <AssetId, LibraryElement>{};
  final byElement = <LibraryElement, AssetId>{};
  Future<void> resolveFile(String rel) async {
    final libraryPath = '${root.path}/$rel';
    final resolved =
        await collection
                .contextFor(libraryPath)
                .currentSession
                .getResolvedLibrary(libraryPath)
            as ResolvedLibraryResult;
    byAssetId[AssetId(packageName, rel)] = resolved.element;
    byElement[resolved.element] = AssetId(packageName, rel);
  }

  final libFilesList = libFiles.keys.toList()..sort();
  for (final rel in libFilesList) {
    await resolveFile(rel);
  }
  for (final rel in testFiles.keys) {
    await resolveFile(rel);
  }

  return FixturePackage(
    dir: root,
    packageName: packageName,
    packageConfig: PackageConfig([
      _packageEntry(packageName, root.path, '3.0'),
    ]),
    resolver: FixturePackageResolver(byAssetId, byElement, packageName),
  );
}
