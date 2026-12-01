// Unit tests for the colocated shared-part builder (mutation-coverage row 35).
//
// Mirrors the fixture strategy of `test/parser/shared_part_builder_cache_test`
// (in-tree fixture dirs so `package:zorphy_annotation` resolves through this
// package's own `package_config.json`), but drives the full `build` path:
// output-name selection from PARSED part directives, the lint header, the
// diagnostics refusal, and the local-roots filter for cross-library bases.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/analysis/session.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:crypto/crypto.dart';
import 'package:glob/glob.dart';
import 'package:package_config/package_config.dart';
import 'package:source_gen/source_gen.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

const _ann = "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

late Directory _dir;
late AnalysisContextCollection _collection;

Future<LibraryElement> _resolve(String fileName) async {
  final libraryPath = '${_dir.path}/$fileName';
  final resolved =
      await _collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  return resolved.element;
}

void main() {
  setUpAll(() {
    final root = Directory('test/.shared_part_builder_tmp').absolute;
    root.createSync(recursive: true);
    _dir = root.createTempSync('fixture_');
    void write(String name, String content) =>
        File('${_dir.path}/$name').writeAsStringSync(content);
    write(
      'plain.dart',
      '$_ann part \'plain.zorphy.dart\';\n\n'
          '@ZorphyValue()\n abstract class \$Alpha {\n String get id;\n}\n',
    );
    write('plain.zorphy.dart', "part of 'plain.dart';\n");
    write(
      'gonly.dart',
      '$_ann part \'gonly.g.dart\';\n\n'
          '@ZorphyValue()\n abstract class \$Bravo {\n String get id;\n}\n',
    );
    write('gonly.g.dart', "part of 'gonly.dart';\n");
    write(
      'both.dart',
      '$_ann part \'both.zorphy.dart\';\n'
          "part 'both.g.dart';\n\n"
          '@ZorphyValue()\n abstract class \$Charlie {\n String get id;\n}\n',
    );
    write('both.zorphy.dart', "part of 'both.dart';\n");
    write('both.g.dart', "part of 'both.dart';\n");
    write(
      'neither.dart',
      '$_ann\n'
          '@ZorphyValue()\n abstract class \$Delta {\n String get id;\n}\n',
    );
    write(
      'wrong.dart',
      '$_ann part \'wrong.other.dart\';\n\n'
          '@ZorphyValue()\n abstract class \$Echo {\n String get id;\n}\n',
    );
    write('wrong.other.dart', "part of 'wrong.dart';\n");
    write('empty.dart', 'int plainNoAnnotations = 0;\n');
    write(
      'bad.dart',
      '$_ann part \'bad.zorphy.dart\';\n\n'
          '@ZorphyEntity()\n abstract class \$NoKey {\n String get label;\n}\n',
    );
    write('bad.zorphy.dart', "part of 'bad.dart';\n");
    // Cross-library hierarchy: the base lives in its own library, the leaf
    // imports it. The builder must re-root the leaf's part at the local node.
    write(
      'base.dart',
      '$_ann\n'
          '@ZorphyValue()\n abstract class \$Base {\n String get id;\n}\n',
    );
    write(
      'leaf.dart',
      '$_ann import \'base.dart\';\n part \'leaf.zorphy.dart\';\n\n'
          '@ZorphyValue()\n abstract class \$Leaf extends \$Base {\n int get extra;\n}\n',
    );
    write('leaf.zorphy.dart', "part of 'leaf.dart';\n");
    _collection = AnalysisContextCollection(includedPaths: [_dir.path]);
  });

  tearDownAll(() {
    if (_dir.existsSync()) _dir.deleteSync(recursive: true);
  });

  Future<Map<String, String>> runBuild(
    String fileName, {
    bool isLibrary = true,
  }) async {
    final element = await _resolve(fileName);
    final resolver = _FakeResolver(
      element,
      _dir.path,
      isLibrary: isLibrary,
      fileName: fileName,
    );
    final buildStep = _FakeBuildStep(resolver, 'lib/$fileName', {
      'lib/$fileName': 'digest-$fileName',
    });
    await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
    return buildStep.writes;
  }

  group('buildExtensions', () {
    test('one input extension maps to both colocated outputs', () {
      expect(zorphySharedPartBuilder(BuilderOptions.empty).buildExtensions, {
        '.dart': ['.zorphy.dart', '.g.dart'],
      });
    });
  });

  group('part-of header and lint header', () {
    test(
      'a .zorphy.dart library keeps its name and gets the headers',
      () async {
        final writes = await runBuild('plain.dart');
        expect(writes.keys, ['lib/plain.zorphy.dart']);
        final content = writes['lib/plain.zorphy.dart']!;
        expect(content, startsWith("part of 'plain.dart';\n\n"));
        expect(
          content,
          contains(
            '// ignore_for_file: UNNECESSARY_CAST\n'
            '// ignore_for_file: type=lint\n',
          ),
        );
        expect(content, contains('class Alpha'));
      },
    );
  });

  group('output extension selection from parsed part directives', () {
    test('a library declaring only the .g.dart part writes .g.dart', () async {
      final writes = await runBuild('gonly.dart');
      expect(writes.keys, ['lib/gonly.g.dart']);
      expect(writes['lib/gonly.g.dart'], contains('class Bravo'));
    });

    test('declaring both parts keeps the established .zorphy.dart', () async {
      final writes = await runBuild('both.dart');
      expect(writes.keys, ['lib/both.zorphy.dart']);
      expect(writes['lib/both.zorphy.dart'], contains('class Charlie'));
    });

    test('declaring no part directive defaults to .zorphy.dart', () async {
      final writes = await runBuild('neither.dart');
      expect(writes.keys, ['lib/neither.zorphy.dart']);
      expect(writes['lib/neither.zorphy.dart'], contains('class Delta'));
    });

    test('a mismatched part name never selects the other extension', () async {
      final writes = await runBuild('wrong.dart');
      expect(writes.keys, ['lib/wrong.zorphy.dart']);
      expect(writes['lib/wrong.zorphy.dart'], contains('class Echo'));
    });
  });

  group('refusals', () {
    test('a non-library input writes nothing', () async {
      final writes = await runBuild('plain.dart', isLibrary: false);
      expect(writes, isEmpty);
    });

    test('a library without zorphy declarations writes nothing', () async {
      final writes = await runBuild('empty.dart');
      expect(writes, isEmpty);
    });

    test('error diagnostics abort generation with a rendered report', () async {
      await expectLater(
        runBuild('bad.dart'),
        throwsA(
          isA<InvalidGenerationSourceError>().having(
            (e) => e.message,
            'message',
            contains('Zorphy v3 archetype diagnostics'),
          ),
        ),
      );
    });
  });

  group('resolveWithCache (ported from the parser suite)', () {
    test('the same digests and session reuse the identical graph', () async {
      final element = await _resolve('plain.dart');
      final step = _FakeBuildStep(
        _FakeResolver(element, _dir.path, fileName: 'plain.dart'),
        'lib/plain.dart',
        {'lib/plain.dart': 'cache-d1'},
      );
      final first = await resolveSharedPartIrWithCacheForTest(step, [
        element,
      ], element);
      expect(first.roots, hasLength(1));
      final second = await resolveSharedPartIrWithCacheForTest(step, [
        element,
      ], element);
      expect(identical(first, second), isTrue);
    });

    test('a changed dependency digest re-resolves', () async {
      final element = await _resolve('plain.dart');
      final resolver = _FakeResolver(
        element,
        _dir.path,
        fileName: 'plain.dart',
      );
      final first = await resolveSharedPartIrWithCacheForTest(
        _FakeBuildStep(resolver, 'lib/plain.dart', {'lib/plain.dart': 'c2a'}),
        [element],
        element,
      );
      final second = await resolveSharedPartIrWithCacheForTest(
        _FakeBuildStep(resolver, 'lib/plain.dart', {'lib/plain.dart': 'c2b'}),
        [element],
        element,
      );
      expect(identical(first, second), isFalse);
    });
  });

  group('cache-policy survivors (sweep 2)', () {
    // The static caches make the eviction/REUSE policy invisible in the
    // resolved graph (re-parsing an unchanged library yields an equal IR),
    // so each test pins one policy knob through the reset/count hooks or
    // graph identity across calls.
    _FakeBuildStep _step(
      LibraryElement element,
      String fileName,
      Map<String, String> digests,
    ) => _FakeBuildStep(
      _FakeResolver(element, _dir.path, fileName: fileName),
      'lib/$fileName',
      digests,
    );

    test(
      'a changed session evicts even when key and libraries repeat',
      () async {
        // Same step, same library list, same fake session object identity
        // SWAPPED: the session branch must clear, so the second resolve is a
        // fresh graph. A flip that only clears when the session is IDENTICAL
        // (and never records it) silently keeps the first entry — the same
        // key with the same library identities would hit.
        resetSharedPartCachesForTest();
        final element = await _resolve('plain.dart');
        final root = _RootStub(session: _FakeSession());
        final step = _step(element, 'plain.dart', {'lib/plain.dart': 'sess'});
        final first = await resolveSharedPartIrWithCacheForTest(step, [
          element,
        ], root);
        root.session = _FakeSession();
        final second = await resolveSharedPartIrWithCacheForTest(step, [
          element,
        ], root);
        expect(
          identical(first, second),
          isFalse,
          reason: 'the session switch must evict the retained graph',
        );
      },
    );

    test('a widened closure reuses the cached parse and pays only for the '
        'new library', () async {
      // Three keyed calls: [plain], [plain, gonly], then the same closure
      // with gonly's digest changed. The parse cache must be consulted on
      // every keyed call (kills the ternary flip that passes `null`), reuse
      // the identical library's parse (kills the identical-flip that skips
      // reuse), and KEEP the entry across calls (kills the negative-limit
      // constant that clears on every insert).
      resetSharedPartCachesForTest();
      final plain = await _resolve('plain.dart');
      final gonly = await _resolve('gonly.dart');
      await resolveSharedPartIrWithCacheForTest(
        _step(plain, 'plain.dart', {'lib/plain.dart': 'p1'}),
        [plain],
        plain,
      );
      await resolveSharedPartIrWithCacheForTest(
        _step(gonly, 'gonly.dart', {
          'lib/plain.dart': 'p1',
          'lib/gonly.dart': 'g1',
        }),
        [plain, gonly],
        gonly,
      );
      expect(sharedPartParsedCallsForTest(), 2);
      expect(
        sharedPartLibraryParsesForTest(),
        2,
        reason: 'plain was reused from the cache; only gonly was parsed',
      );
      await resolveSharedPartIrWithCacheForTest(
        _step(gonly, 'gonly.dart', {
          'lib/plain.dart': 'p1',
          'lib/gonly.dart': 'g2',
        }),
        [plain, gonly],
        gonly,
      );
      expect(sharedPartParsedCallsForTest(), 3);
      expect(
        sharedPartLibraryParsesForTest(),
        3,
        reason: 'plain stays cached across calls; only g2 reparses gonly',
      );
    });

    test(
      'the graph cache keeps its full bound and clears only on overflow',
      () async {
        // Fill exactly `_irCacheLimit` (128) entries: the oldest must still
        // hit (kills every early-clear flip — `>=`, `==`, negation, negative
        // constant). One more insert overflows: the cache must have cleared,
        // so the oldest key misses (kills never-clear flips — `<`, negated
        // condition, deleted clear statement).
        resetSharedPartCachesForTest();
        final element = await _resolve('plain.dart');
        final stepFor = (int i) =>
            _step(element, 'plain.dart', {'lib/plain.dart': 'fill-$i'});
        final firstIr = await resolveSharedPartIrWithCacheForTest(stepFor(0), [
          element,
        ], element);
        for (var i = 1; i < 128; i++) {
          await resolveSharedPartIrWithCacheForTest(stepFor(i), [
            element,
          ], element);
        }
        final hit = await resolveSharedPartIrWithCacheForTest(stepFor(0), [
          element,
        ], element);
        expect(
          identical(hit, firstIr),
          isTrue,
          reason: '128 entries are within the bound — no eviction yet',
        );
        await resolveSharedPartIrWithCacheForTest(stepFor(128), [
          element,
        ], element);
        final evicted = await resolveSharedPartIrWithCacheForTest(stepFor(0), [
          element,
        ], element);
        expect(
          identical(evicted, firstIr),
          isFalse,
          reason: 'the 129th insert must clear the whole cache',
        );
      },
    );

    test(
      'the library cache keeps its full bound and clears only on overflow',
      () async {
        // Unique digests give each call a fresh `'path=digest'` key, so the
        // parse cache reaches its 512-bound without new libraries. Exactly 512
        // entries must NOT evict (kills the early-clear flips `>=`, `==`, the
        // negation, and the negative-limit constant); the 513th insert must
        // clear (kills the deleted `_boundCache(_libraryIrCache, ...)`
        // statement and the never-clear flips).
        resetSharedPartCachesForTest();
        final plain = await _resolve('plain.dart');
        final gonly = await _resolve('gonly.dart');
        final stepPlain = (int i) =>
            _step(plain, 'plain.dart', {'lib/plain.dart': 'lfill-$i'});
        for (var i = 0; i < 512; i++) {
          await resolveSharedPartIrWithCacheForTest(stepPlain(i), [
            plain,
          ], plain);
        }
        // Reuse hit at exactly the bound: re-parsing plain here would grow the
        // cache past 512 and clear it, failing the size assertion below.
        await resolveSharedPartIrWithCacheForTest(stepPlain(0), [plain], plain);
        expect(
          sharedPartLibraryCacheSizeForTest(),
          512,
          reason: 'exactly 512 entries are within the bound — no eviction yet',
        );
        // 513th insert: over the bound, the trim clears the WHOLE cache —
        // including the entry just inserted (documented trim-to-clear).
        await resolveSharedPartIrWithCacheForTest(
          _step(gonly, 'gonly.dart', {'lib/gonly.dart': 'lg-0'}),
          [gonly],
          gonly,
        );
        expect(
          sharedPartLibraryCacheSizeForTest(),
          0,
          reason: 'the overflow insert must clear the whole cache',
        );

        // Nothing survived in the LIBRARY cache — but the graph cache still
        // holds the lfill-0 closure, so probe with a FRESH closure key: the
        // parse loop must run and plain's library key must MISS (re-inserting
        // it grows the cache from 0 to 1; a never-clear cache would show 514).
        await resolveSharedPartIrWithCacheForTest(
          _step(plain, 'plain.dart', {'lib/plain.dart': 'lfill-999'}),
          [plain],
          plain,
        );
        expect(
          sharedPartLibraryCacheSizeForTest(),
          1,
          reason: 'plain must have been evicted and re-inserted',
        );
      },
    );
  });

  group('cross-library build walk (sweep 2)', () {
    test(
      'a local leaf under a cross-library base re-roots the emitted part',
      () async {
        // The collect walk adds a local node only when its parent is NOT
        // local (the topmost local segment). Flipping the parent test drops
        // the leaf — nothing is emitted; swapping the recursion arguments
        // recurses forever. Both die on this fixture.
        final writes = await runBuild('leaf.dart');
        expect(writes.keys, ['lib/leaf.zorphy.dart']);
        final content = writes['lib/leaf.zorphy.dart']!;
        expect(content, contains('class Leaf'));
        expect(
          content,
          isNot(contains('class Base')),
          reason: 'the base belongs to its own library, never this part',
        );
      },
    );
  });
}

/// A `LibraryElement` stub exposing only what `resolveWithCache` reads from
/// the ROOT: the session getter and object identity. `session` is typed
/// non-nullable exactly as the analyzer declares it on `LibraryElement`.
class _RootStub implements LibraryElement {
  _RootStub({required this.session});

  @override
  AnalysisSession session;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('root stub: identity and session only');
}

/// An `AnalysisSession` stand-in used purely for object identity.
class _FakeSession implements AnalysisSession {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('session stub: identity only');
}

class _FakeBuildStep implements BuildStep {
  _FakeBuildStep(this._resolver, this.inputPath, Map<String, String> digests)
    : digests = {...digests},
      writes = <String, String>{};

  final _FakeResolver _resolver;
  final String inputPath;
  final Map<String, String> digests;
  final Map<String, String> writes;

  @override
  AssetId get inputId => AssetId('test_pkg', inputPath);

  @override
  Resolver get resolver => _resolver;

  @override
  Future<LibraryElement> get inputLibrary async => _resolver.root;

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
  Future<T> fetchResource<T>(Resource<T> resource) async =>
      throw UnsupportedError('No resource manager in unit test');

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
    writes[id.path] = await contents;
  }

  @override
  Future<PackageConfig> get packageConfig async =>
      PackageConfig(const <Package>[]);

  @override
  Future<LibrarySourceSink?> get librarySourceSink async => null;
}

class _FakeResolver implements Resolver {
  _FakeResolver(
    this.root,
    this.dirPath, {
    bool isLibrary = true,
    required this.fileName,
  }) : _isLibraryOk = isLibrary;
  final LibraryElement root;
  final String dirPath;
  final bool _isLibraryOk;
  final String fileName;

  @override
  Future<bool> isLibrary(AssetId assetId) async => _isLibraryOk;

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
  Future<AssetId> assetIdForElement(Element element) async => AssetId(
    'test_pkg',
    'lib/${(element as LibraryElement).uri.pathSegments.last}',
  );
}
