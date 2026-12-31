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
import 'package:test/test.dart';

/// A fresh temp fixture directory under [parent], inside the zorphy package.
///
/// The fixture is registered with `addTearDown` so a test that throws — or a
/// caller that forgets — still removes it; no `test/.shared_part_*_tmp/
/// fixture_*` leaks into the working tree (issue #1602). The caller-supplied
/// parent container is deliberately NOT deleted: parallel test files share
/// that name, and a recursive parent delete collides with a parallel reader
/// (measured: 3 regressions in test/shared_part_builder).
Directory makeSharedPartFixtureDir(String parent) {
  final root = Directory(parent).absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  });
  return fixture;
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

/// Resolves [fileName] inside [dirPath] and returns a [SingleLibraryResolver]
/// over it that ALSO carries the resolved [CompilationUnit], so the builder's
/// AST-based checks (which need the unit to read declared part directives)
/// work in the unit-test harness (whose Resolver otherwise throws on
/// `compilationUnitFor`).
Future<SingleLibraryResolver> resolveSharedPartRootResolver(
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
  final unit = resolved.units.first.unit;
  return SingleLibraryResolver(resolved.element, unit);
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

/// A [Resolver] over one already-resolved root library, carrying the resolved
/// [CompilationUnit] so AST-based builder checks work in the unit-test
/// harness.
class SingleLibraryResolver implements Resolver {
  SingleLibraryResolver(this.root, [CompilationUnit? unit]) : _unit = unit;
  final LibraryElement root;
  CompilationUnit? _unit;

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
  }) async {
    final cached = _unit;
    if (cached != null) return cached;
    // Lazy fallback: callers that build the resolver from a bare LibraryElement
    // (no unit supplied) still get the root library's unit, so AST-based
    // builder checks (reading declared part directives) work. Cached on first
    // resolution. The harness is single-library, so the root unit serves the
    // builder's input.
    final libraryPath = root.uri.toFilePath();
    final collection = AnalysisContextCollection(
      includedPaths: [Directory(libraryPath).parent.path],
    );
    final resolved =
        await collection
                .contextFor(libraryPath)
                .currentSession
                .getResolvedLibrary(libraryPath)
            as ResolvedLibraryResult;
    final resolvedUnit = resolved.units.first.unit;
    _unit = resolvedUnit;
    return resolvedUnit;
  }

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
