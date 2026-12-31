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
import 'package:zorphy/src/shared_part_builder.dart';

void main() {
  group('_ZorphySharedPartBuilder IR cache lifetime', () {
    late LibraryElement root;
    late _FakeResolver resolver;
    late _FakeBuildStep buildStep;
    late Directory tempDir;

    setUp(() async {
      tempDir = _makeFixtureDir();
      File('${tempDir.path}/nodes.zorphy.dart')
          .writeAsStringSync('part of \'nodes.dart\';\n');
      File('${tempDir.path}/nodes.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n\n"
        '@ZorphyValue()\n'
        'abstract class \$Shape {\n'
        '  String get id;\n'
        '}\n',
      );
      root = await _resolveRoot(tempDir.path);
      resolver = _FakeResolver(root);
      buildStep = _FakeBuildStep(resolver, {'lib/nodes.dart': 'd1'})
        ..wrapResolverInDelegating = true;
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('returns identical cached instance across sequential calls with new DelegatingResolver wrappers', () async {
      final first = await resolveSharedPartIrWithCacheForTest(buildStep, [
        root,
      ], root);
      expect(first.roots, hasLength(1));

      // Simulate build_runner 2.17.1 BuildStepImpl.resolver wrapping the same
      // delegate in a fresh DelegatingResolver instance on every property read.
      final second = await resolveSharedPartIrWithCacheForTest(buildStep, [
        root,
      ], root);

      expect(identical(first, second), isTrue);
    });

    test('misses and re-resolves when a dependency digest changes', () async {
      final first = await resolveSharedPartIrWithCacheForTest(buildStep, [
        root,
      ], root);
      expect(first.roots, hasLength(1));

      buildStep.digests['lib/nodes.dart'] = 'd2';
      final second = await resolveSharedPartIrWithCacheForTest(buildStep, [
        root,
      ], root);

      expect(identical(first, second), isFalse);
    });

    test('misses and re-resolves when the analysis session changes', () async {
      final first = await resolveSharedPartIrWithCacheForTest(buildStep, [
        root,
      ], root);
      expect(first.roots, hasLength(1));

      final nextDir = _makeFixtureDir();
      File('${nextDir.path}/nodes.zorphy.dart')
          .writeAsStringSync('part of \'nodes.dart\';\n');
      File('${nextDir.path}/nodes.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n\n"
        '@ZorphyValue()\n'
        'abstract class \$Shape {\n'
        '  String get id;\n'
        '}\n',
      );
      final newRoot = await _resolveRoot(nextDir.path);
      final newResolver = _FakeResolver(newRoot);
      final nextStep = _FakeBuildStep(newResolver, {'lib/nodes.dart': 'd1'});
      final second = await resolveSharedPartIrWithCacheForTest(nextStep, [
        newRoot,
      ], newRoot);

      expect(identical(first, second), isFalse);
      nextDir.deleteSync(recursive: true);
    });

    test(
      'a different library under the same key is never served stale',
      () async {
        final dir = _makeFixtureDir();
        addTearDown(() {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        File('${dir.path}/nodes.zorphy.dart')
            .writeAsStringSync("part of 'nodes.dart';\n");
        File('${dir.path}/nodes.dart').writeAsStringSync(
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "part 'nodes.zorphy.dart';\n\n"
          '@ZorphyValue()\n'
          r'abstract class $Shape {'
          '\n'
          '  String get id;\n'
          '}\n',
        );
        File('${dir.path}/widget.zorphy.dart')
            .writeAsStringSync("part of 'widget.dart';\n");
        File('${dir.path}/widget.dart').writeAsStringSync(
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "part 'widget.zorphy.dart';\n\n"
          '@ZorphyValue()\n'
          r'abstract class $Widget {'
          '\n'
          '  int get count;\n'
          '}\n',
        );

        // ONE context collection: both libraries resolve under the SAME
        // analysis session, so the cache is not invalidated between calls.
        final collection = AnalysisContextCollection(includedPaths: [dir.path]);
        Future<LibraryElement> resolve(String fileName) async {
          final path = '${dir.path}/$fileName';
          final resolved =
              await collection
                      .contextFor(path)
                      .currentSession
                      .getResolvedLibrary(path)
                  as ResolvedLibraryResult;
          return resolved.element;
        }

        final shape = await resolve('nodes.dart');
        final widget = await resolve('widget.dart');
        expect(identical(shape.session, widget.session), isTrue);

        // The fake resolver answers the same asset id for either element, so
        // both calls share one library-cache key.
        final first = await resolveSharedPartIrWithCacheForTest(
          _FakeBuildStep(_FakeResolver(shape), {'lib/nodes.dart': 'd1'}),
          [shape],
          shape,
        );
        final second = await resolveSharedPartIrWithCacheForTest(
          _FakeBuildStep(_FakeResolver(widget), {'lib/nodes.dart': 'd1'}),
          [widget],
          widget,
        );

        expect(first.roots.single.qualifiedName, contains('Shape'));
        expect(second.roots.single.qualifiedName, contains('Widget'));
      },
    );

    test('cache validity is keyed by session, falling back to root', () {
      final session = root.session;
      expect(SharedPartCacheDebug.validFor(null, root, root), isTrue);
      expect(SharedPartCacheDebug.validFor(null, root, Object()), isFalse);
      expect(SharedPartCacheDebug.validFor(session, root, session), isTrue);
      expect(SharedPartCacheDebug.validFor(session, root, Object()), isFalse);
    });

    test('retains the production cache bounds by default', () {
      expect(SharedPartCacheDebug.irLimit, 128);
      expect(SharedPartCacheDebug.libraryIrLimit, 512);
    });

    test('keys the retained entries on the analysis session', () async {
      SharedPartCacheDebug.reset();
      buildStep.digests['lib/nodes.dart'] = 's1';
      await resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
      expect(identical(SharedPartCacheDebug.key, root.session), isTrue);
      SharedPartCacheDebug.reset();
    });

    test('stores one parsed library entry per resolved closure', () async {
      SharedPartCacheDebug.reset();
      buildStep.digests['lib/nodes.dart'] = 'p1';
      await resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
      expect(SharedPartCacheDebug.libraryIrLength, 1);
      SharedPartCacheDebug.reset();
    });

    test('evicts the IR cache at the bound, not past it', () async {
      final saved = SharedPartCacheDebug.irLimit;
      addTearDown(() {
        SharedPartCacheDebug.irLimit = saved;
        SharedPartCacheDebug.reset();
      });
      SharedPartCacheDebug.reset();
      SharedPartCacheDebug.irLimit = 2;

      Future<void> resolveWithDigest(String digest) {
        buildStep.digests['lib/nodes.dart'] = digest;
        return resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
      }

      await resolveWithDigest('k1');
      await resolveWithDigest('k2');
      expect(SharedPartCacheDebug.irLength, 2);

      // A third key overflows the bound: the OLDEST (k1) is evicted and the
      // bound is held (2) — the whole cache is no longer cleared.
      await resolveWithDigest('k3');
      expect(SharedPartCacheDebug.irLength, 2);

      await resolveWithDigest('k4');
      expect(SharedPartCacheDebug.irLength, 2);

      // Lowered below the retained length: eviction holds the new bound.
      SharedPartCacheDebug.irLimit = 1;
      await resolveWithDigest('k5');
      expect(SharedPartCacheDebug.irLength, 1);
    });

    test('evicts the parsed-library cache at the bound, not past it', () async {
      final saved = SharedPartCacheDebug.libraryIrLimit;
      addTearDown(() {
        SharedPartCacheDebug.libraryIrLimit = saved;
        SharedPartCacheDebug.reset();
      });
      SharedPartCacheDebug.reset();
      SharedPartCacheDebug.libraryIrLimit = 2;

      Future<void> resolveWithDigest(String digest) {
        buildStep.digests['lib/nodes.dart'] = digest;
        return resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
      }

      await resolveWithDigest('l1');
      await resolveWithDigest('l2');
      expect(SharedPartCacheDebug.libraryIrLength, 2);

      // A third key overflows the bound: the OLDEST parsed library is evicted
      // and the bound is held (2) — the whole cache is no longer cleared.
      await resolveWithDigest('l3');
      expect(SharedPartCacheDebug.libraryIrLength, 2);

      await resolveWithDigest('l4');
      expect(SharedPartCacheDebug.libraryIrLength, 2);

      // Lowered below the retained length: eviction holds the new bound.
      SharedPartCacheDebug.libraryIrLimit = 1;
      await resolveWithDigest('l5');
      expect(SharedPartCacheDebug.libraryIrLength, 1);
    });
  });
}

/// Creates a fixture directory INSIDE the package tree so
/// `package:zorphy_annotation` resolves through the package's own
/// `.dart_tool/package_config.json`.
///
/// A copied `package_config.json` under the system temp breaks under every
/// analyzer version (analyzer_compat 13/14 red): its `rootUri` entries are
/// relative to `.dart_tool/`, so the copy points `zorphy_annotation` at a
/// non-existent sibling and `@ZorphyValue()` fails to resolve. This mirrors
/// the in-tree fixture pattern `test/parser/polymorphic_ir_test.dart` uses.
Directory _makeFixtureDir() {
  final root = Directory('test/.shared_part_cache_tmp').absolute;
  root.createSync(recursive: true);
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  return root.createTempSync('fixture_');
}

Future<LibraryElement> _resolveRoot(String dirPath) async {
  final libraryPath = '$dirPath/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [dirPath]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  return resolved.element;
}

class _FakeBuildStep implements BuildStep {
  _FakeBuildStep(this._resolver, Map<String, String> initialDigests)
    : digests = {...initialDigests};

  @override
  Resolver get resolver => wrapResolverInDelegating
      ? _DelegatingResolver(delegate: _resolver)
      : _resolver;
  final Resolver _resolver;
  bool wrapResolverInDelegating = false;

  final Map<String, String> digests;

  @override
  AssetId get inputId => AssetId('test_pkg', 'lib/nodes.dart');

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
  }) async {}

  @override
  Future<PackageConfig> get packageConfig async =>
      PackageConfig(const <Package>[]);

  @override
  Future<LibrarySourceSink?> get librarySourceSink async => null;
}

class _DelegatingResolver implements Resolver {
  _DelegatingResolver({required this._delegate});
  final Resolver _delegate;

  @override
  Future<bool> isLibrary(AssetId assetId) => _delegate.isLibrary(assetId);

  @override
  Stream<LibraryElement> get libraries => _delegate.libraries;

  @override
  Future<AstNode?> astNodeFor(Fragment fragment, {bool resolve = false}) =>
      _delegate.astNodeFor(fragment, resolve: resolve);

  @override
  Future<CompilationUnit> compilationUnitFor(
    AssetId assetId, {
    bool allowSyntaxErrors = false,
  }) => _delegate.compilationUnitFor(
    assetId,
    allowSyntaxErrors: allowSyntaxErrors,
  );

  @override
  Future<LibraryElement> libraryFor(
    AssetId assetId, {
    bool allowSyntaxErrors = false,
  }) => _delegate.libraryFor(assetId, allowSyntaxErrors: allowSyntaxErrors);

  @override
  Future<LibraryElement?> findLibraryByName(String libraryName) =>
      _delegate.findLibraryByName(libraryName);

  @override
  Future<AssetId> assetIdForElement(Element element) =>
      _delegate.assetIdForElement(element);
}

class _FakeResolver implements Resolver {
  _FakeResolver(this.root);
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
