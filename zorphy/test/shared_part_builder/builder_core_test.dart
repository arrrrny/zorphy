// Paired test for
// zorphy/lib/src/shared_part_builder/builder_core.dart — the
// _ZorphySharedPartBuilder build path and the _CachedIr IR cache.
//
// The class is library-private; its behavior is reached through the root's
// builder entry and resolveSharedPartIrWithCacheForTest. A source this PR adds
// under lib/ carries its mirrored asserting test (AGENTS.md §3.9).

@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

class _FixtureResolver implements Resolver {
  _FixtureResolver(this._libs);

  final Map<AssetId, LibraryElement> _libs;

  static AssetId _idFor(String rel) => AssetId('test_pkg', rel);

  static AssetId _prefixed(AssetId id) =>
      id.path.startsWith('lib/') ? id : AssetId(id.package, 'lib/${id.path}');

  @override
  Future<bool> isLibrary(AssetId assetId) async =>
      _libs.containsKey(assetId) || _libs.containsKey(_prefixed(assetId));

  @override
  Stream<LibraryElement> get libraries async* {
    for (final l in _libs.values) {
      yield l;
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
  }) async => _libs[assetId] ?? _libs[_prefixed(assetId)] ?? _libs.values.first;

  @override
  Future<LibraryElement?> findLibraryByName(String libraryName) async => null;

  @override
  Future<AssetId> assetIdForElement(Element element) async {
    for (final e in _libs.entries) {
      if (identical(e.value, element)) return e.key;
    }
    throw StateError('not a fixture library: $element');
  }
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_tmp');
  });
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void write(String name, String content) =>
      File('${tempDir.path}/$name').writeAsStringSync(content);

  Future<LibraryElement> resolve(String fileName) =>
      resolveSharedPartRoot(tempDir.path, fileName);

  /// Like [resolve] but returns the resolver carrying the resolved
  /// [CompilationUnit], so the builder's AST-based part-directive checks can
  /// read the unit (the bare `SingleLibraryResolver` throws on
  /// `compilationUnitFor` in this harness).
  Future<SingleLibraryResolver> resolveResolver(String fileName) =>
      resolveSharedPartRootResolver(tempDir.path, fileName);

  // A value archetype with one required field — enough to exercise the whole
  // emit path (class + codec) without tripping any parser edge case.
  const fixture = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Shape {
  String get id;
}
''';

  test('a fixture library emits its colocated shared part', () async {
    write('nodes.dart', fixture);
    final resolver = await resolveResolver('nodes.dart');
    final buildStep = CapturingBuildStep(resolver, {'lib/nodes.dart': 'd1'});
    await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
    final output = buildStep.written.values.single;
    // The root's `part of` header (via _withLintHeader/_format in the root)
    // and the generated class + codec (via the builder_core compose path).
    expect(output, contains("part of 'nodes.dart';"));
    expect(output, contains('Shape'));
    expect(output, contains('toWire'));
  });

  test(
    'the IR cache serves the identical graph for an unchanged closure',
    () async {
      write('nodes.dart', fixture);
      final root = await resolve('nodes.dart');
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });
      final first = await resolveSharedPartIrWithCacheForTest(buildStep, [
        root,
      ], root);
      final second = await resolveSharedPartIrWithCacheForTest(buildStep, [
        root,
      ], root);
      expect(identical(first, second), isTrue);
    },
  );

  test('the IR cache re-resolves when a dependency digest changes', () async {
    write('nodes.dart', fixture);
    final root = await resolve('nodes.dart');
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/nodes.dart': 'd1',
    });
    final first = await resolveSharedPartIrWithCacheForTest(buildStep, [
      root,
    ], root);
    buildStep.digests['lib/nodes.dart'] = 'd2';
    final second = await resolveSharedPartIrWithCacheForTest(buildStep, [
      root,
    ], root);
    expect(identical(first, second), isFalse);
  });

  /// Builds [input] from the given (already resolved, same-session) libraries
  /// and returns the generated `lib/<name>.zorphy.dart` text. Each caller
  /// resolves its libraries from a FRESH session, so consecutive calls get
  /// different AnalysisSessions (the #1438 condition).
  Future<String> buildSession(List<LibraryElement> libs, String input) async {
    final byId = <AssetId, LibraryElement>{};
    for (final l in libs) {
      byId[_FixtureResolver._idFor('lib/${l.uri.pathSegments.last}')] = l;
      byId[_FixtureResolver._idFor(l.uri.pathSegments.last)] = l;
    }
    final buildStep = CapturingBuildStep(
      _FixtureResolver(byId),
      {'lib/$input': 'd1'},
      inputId: AssetId('test_pkg', 'lib/$input'),
      // The fixture root as the package config, so the graph enumerates the
      // FIXTURE lib/ (not the zorro checkout) and includes extra.dart once
      // it exists.
      packageConfig: PackageConfig([
        Package('test_pkg', Uri.directory(tempDir.path)),
      ]),
    );
    await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
    final outKey = 'lib/${input.split('.').first}.zorphy.dart';
    if (!buildStep.written.containsKey(outKey)) {
      throw StateError('no output at $outKey');
    }
    return buildStep.written[outKey]!;
  }

  test('a new AnalysisSession never receives a stale _PkgGraph (#1438)', () async {
    // lib/nodes.dart declares the base; lib/extra.dart (added between builds)
    // declares a cross-library subtype. The package graph is cached per
    // (session, root). Under the bug the key is the constant session string,
    // so build 2 in a new session reuses build 1's graph and misses
    // extra.dart; with the fix each session gets its own fresh graph.
    // Build 1 — session S1, no extra.dart. Caches S1's graph.
    // Fixture layout: package root = tempDir.path, sources in tempDir.path/lib
    // (so the package graph enumerates the fixture lib/, not the zorro checkout).
    Directory('${tempDir.path}/lib').createSync();
    write('lib/nodes.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
class \$Shape {
  final String id;
  const \$Shape(this.id);
}
''');

    // Build 1 — session S1, no extra.dart. Caches S1's graph.
    final s1Libs = await resolveLibrariesFromSession('${tempDir.path}/lib', [
      'nodes.dart',
    ]);
    await buildSession(s1Libs, 'nodes.dart');
    final s1 = s1Libs.first.session;
    final rootPath = tempDir.path;
    expect(
      SharedPartCacheDebug.packageGraphLibrariesFor(
        s1,
        rootPath,
      ).any((uri) => uri.endsWith('lib/extra.dart')),
      isFalse,
      reason: 'S1 graph should not contain the not-yet-added extra.dart',
    );

    // Add the cross-library subtype, then build 2 — a NEW session S2.
    write('lib/extra.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'nodes.dart';
part 'extra.zorphy.dart';

class \$ShapeTriangle extends \$Shape {
  const \$ShapeTriangle(super.id);
}
''');
    final s2Libs = await resolveLibrariesFromSession('${tempDir.path}/lib', [
      'nodes.dart',
      'extra.dart',
    ]);
    await buildSession(s2Libs, 'nodes.dart');
    final s2 = s2Libs.first.session;

    // The regression: S2 (new session) must have a FRESH graph containing
    // extra.dart. Under the bug S2 reuses S1's constant-keyed graph, which
    // predates extra.dart, so this fails. With the fix (per-session Expando)
    // S2 gets its own graph and passes.
    expect(
      SharedPartCacheDebug.packageGraphLibrariesFor(
        s2,
        rootPath,
      ).any((uri) => uri.endsWith('lib/extra.dart')),
      isTrue,
      reason: 'new session S2 received a stale _PkgGraph (missing extra.dart)',
    );
    // And S1's graph is unchanged — the cache did not bleed forward/back.
    expect(
      SharedPartCacheDebug.packageGraphLibrariesFor(
        s1,
        rootPath,
      ).any((uri) => uri.endsWith('lib/extra.dart')),
      isFalse,
      reason: 'S1 graph should not gain extra.dart from the S2 build',
    );
  });

  test('a library without the part directive is refused (--> fix:) and writes no output', () async {
    write('nodes.dart', r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $Shape {
  String get id;
}
'''); // deliberately no `part 'nodes.zorphy.dart';`
    final resolver = await resolveResolver('nodes.dart');
    final buildStep = CapturingBuildStep(resolver, {'lib/nodes.dart': 'd1'});

    await expectLater(
      zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep),
      throwsA(
        predicate(
          (e) => (e as dynamic).message.toString().contains('--> fix:'),
          'refusal message mentions --> fix:',
        ),
      ),
    );
    expect(
      buildStep.written,
      isEmpty,
      reason: 'no orphan .zorphy.dart may be written',
    );
  });

  test('a library with the part directive builds and writes its part (negative control)', () async {
    write('nodes.dart', r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Shape {
  String get id;
}
''');
    final resolver = await resolveResolver('nodes.dart');
    final buildStep = CapturingBuildStep(resolver, {'lib/nodes.dart': 'd1'});

    await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
    expect(buildStep.written, isNotEmpty);
    expect(buildStep.written.values.single, contains("part of 'nodes.dart';"));
  });
}
