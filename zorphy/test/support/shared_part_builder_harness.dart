// Shared harness for driving the REAL `zorphySharedPartBuilder` in unit tests
// without build_runner: an analyzer-resolved fixture library plus a fake
// [BuildStep] that captures every written asset.
//
// The fixture directory MUST live under the zorphy package's test tree so the
// analyzer resolves `package:zorphy_annotation` through the package's own
// `.dart_tool/package_config.json` by walking up the directory chain.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:crypto/crypto.dart';
import 'package:glob/glob.dart';
import 'package:package_config/package_config.dart';

/// A fresh temp fixture directory under [parent], inside the zorphy package.
Directory makeSharedPartFixtureDir(String parent) {
  final root = Directory(parent).absolute;
  root.createSync(recursive: true);
  return root.createTempSync('fixture_');
}

/// Resolves [fileName] inside [dirPath] to its analyzer [LibraryElement].
Future<LibraryElement> resolveSharedPartRoot(
  String dirPath,
  String fileName,
) async {
  final libraryPath = '$dirPath/$fileName';
  final collection = AnalysisContextCollection(includedPaths: [dirPath]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  return resolved.element;
}

/// A [BuildStep] that records what the builder writes, so a test can assert
/// on the exact output asset ids and bytes handed to `writeAsString`.
class CapturingBuildStep implements BuildStep {
  CapturingBuildStep(
    this._resolver,
    Map<String, String> initialDigests, {
    AssetId? inputId,
    PackageConfig? packageConfig,
  }) : digests = {...initialDigests},
       _inputId = inputId ?? AssetId('test_pkg', 'lib/nodes.dart'),
       _packageConfig = packageConfig ?? PackageConfig(const <Package>[]);

  final Resolver _resolver;
  final AssetId _inputId;
  final PackageConfig _packageConfig;
  final Map<String, String> digests;
  final Map<String, String> written = {};

  @override
  Resolver get resolver => _resolver;

  @override
  AssetId get inputId => _inputId;

  @override
  Future<LibraryElement> get inputLibrary async => resolver.libraryFor(inputId);

  @override
  Iterable<AssetId> get allowedOutputs => const [];

  @override
  Future<bool> canRead(AssetId id) async => true;

  @override
  Future<Digest> digest(AssetId id, {bool track = true}) async =>
      Digest(utf8.encode(digests[id.path] ?? ''));

  @override
  Stream<AssetId> findAssets(Glob glob) => const Stream.empty();

  @override
  Future<T> fetchResource<T>(Resource<T> resource) async {
    throw UnsupportedError('No resource manager in unit test');
  }

  @override
  Future<String> readAsString(AssetId id, {Encoding encoding = utf8}) async =>
      '';

  @override
  Future<List<int>> readAsBytes(AssetId id) async => const [];

  @override
  void reportUnusedAssets(Iterable<AssetId> ids) {}

  @override
  T trackStage<T>(
    String label,
    T Function() action, {
    bool isExternal = false,
  }) => action();

  @override
  Future<void> writeAsBytes(AssetId id, FutureOr<List<int>> bytes) async {}

  @override
  Future<void> writeAsString(
    AssetId id,
    FutureOr<String> contents, {
    Encoding encoding = utf8,
  }) async {
    written[id.path] = await contents;
  }

  @override
  Future<PackageConfig> get packageConfig async => _packageConfig;

  @override
  Future<LibrarySourceSink?> get librarySourceSink async => null;
}

/// A [Resolver] over one already-resolved root library.
class SingleLibraryResolver implements Resolver {
  SingleLibraryResolver(this.root);
  final LibraryElement root;

  @override
  Future<bool> isLibrary(AssetId assetId) async => true;

  @override
  Stream<LibraryElement> get libraries => Stream.value(root);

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
  }) async => root;

  @override
  Future<LibraryElement?> findLibraryByName(String libraryName) async => null;

  @override
  Future<AssetId> assetIdForElement(Element element) async =>
      AssetId('test_pkg', 'lib/nodes.dart');
}

/// Resolves every [fileNames] in [dirPath] from ONE [AnalysisContextCollection],
/// so the returned libraries share a session (the shared-part IR builder caches
/// per session) and a sibling library can join the root's graph in one call.
Future<List<LibraryElement>> resolveLibrariesFromSession(
  String dirPath,
  List<String> fileNames,
) async {
  final collection = AnalysisContextCollection(includedPaths: [dirPath]);
  return [
    for (final fileName in fileNames)
      (await collection
                  .contextFor('$dirPath/$fileName')
                  .currentSession
                  .getResolvedLibrary('$dirPath/$fileName')
              as ResolvedLibraryResult)
          .element,
  ];
}

/// A [Resolver] over several already-resolved libraries, each under its own
/// asset id, so the shared-part IR builder digests every library in the closure
/// separately (one asset id for all would collapse them into a single cache
/// entry and drop the siblings from the graph).
class MultiLibraryResolver implements Resolver {
  MultiLibraryResolver(this._byAssetId);

  final Map<AssetId, LibraryElement> _byAssetId;

  static Map<AssetId, LibraryElement> forLibraries(
    List<LibraryElement> libraries,
  ) => {
    for (final library in libraries)
      AssetId('test_pkg', 'lib/${library.uri.pathSegments.last}'): library,
  };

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
  }) => throw UnimplementedError();

  @override
  Future<LibraryElement> libraryFor(
    AssetId assetId, {
    bool allowSyntaxErrors = false,
  }) async => _byAssetId[assetId]!;

  @override
  Future<LibraryElement?> findLibraryByName(String libraryName) async => null;

  @override
  Future<AssetId> assetIdForElement(Element element) async {
    for (final entry in _byAssetId.entries) {
      if (identical(entry.value, element)) return entry.key;
    }
    throw StateError('not a fixture library: $element');
  }
}
