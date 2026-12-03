// Regression for arrrrny/zorphy#584: the shared-part builder must write
// FORMATTED Dart, so a pure regeneration is a byte-clean no-op against the
// committed parts and consumers never need a `dart format` step after a
// generate.
//
// The builder used to assemble `part of` + lint header + the composer's
// fragment and hand it straight to `writeAsString`. The composer joins its
// individually-formatted fragments with a blank line, so the assembled source
// carries two blank lines between top-level declarations and over-long
// literals the formatter would wrap — exactly the diff issue #584 measured.
//
// This test drives the REAL builder (`zorphySharedPartBuilder`) over a fixture
// library, captures what it writes, and asserts the output is a fixed point of
// `DartFormatter`: formatting it again changes nothing. That is the property
// the issue asks for — regeneration is a no-op — pinned at the write boundary.

@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:crypto/crypto.dart';
import 'package:dart_style/dart_style.dart';
import 'package:glob/glob.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

void main() {
  group('shared-part builder writes formatted Dart (#584)', () {
    late Directory tempDir;
    late LibraryElement root;
    late _CapturingBuildStep buildStep;

    setUp(() async {
      tempDir = _makeFixtureDir();
      File(
        '${tempDir.path}/nodes.zorphy.dart',
      ).writeAsStringSync('part of \'nodes.dart\';\n');
      // A value with a long string field: the formatter wraps a long
      // `expected:`-style literal at 80 cols, the exact symptom #584 measured.
      File('${tempDir.path}/nodes.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n\n"
        '@ZorphyValue()\n'
        'abstract class \$Shape {\n'
        '  String get id;\n'
        '  String get expected;\n'
        '}\n',
      );
      root = await _resolveRoot(tempDir.path);
      buildStep = _CapturingBuildStep(_FakeResolver(root), {
        'lib/nodes.dart': 'd1',
      });
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('emitted source is a fixed point of DartFormatter', () async {
      await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);

      final written = buildStep.written['lib/nodes.zorphy.dart'];
      expect(written, isNotNull, reason: 'builder wrote no output');
      final emitted = written!;

      final formatter = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      );
      final reformatted = formatter.format(emitted);

      expect(
        reformatted,
        equals(emitted),
        reason:
            'builder output is not formatted — a regeneration would show '
            'a non-empty git diff until `dart format` runs (#584)',
      );
    });
  });
}

Directory _makeFixtureDir() {
  final root = Directory('test/.shared_part_format_tmp').absolute;
  root.createSync(recursive: true);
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

/// A [BuildStep] that records what the builder writes, so the test can assert
/// on the exact bytes handed to `writeAsString`.
class _CapturingBuildStep implements BuildStep {
  _CapturingBuildStep(this._resolver, Map<String, String> initialDigests)
    : digests = {...initialDigests};

  final Resolver _resolver;
  final Map<String, String> digests;
  final Map<String, String> written = {};

  @override
  Resolver get resolver => _resolver;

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
  }) async {
    written[id.path] = await contents;
  }

  @override
  Future<PackageConfig> get packageConfig async =>
      PackageConfig(const <Package>[]);

  @override
  Future<LibrarySourceSink?> get librarySourceSink async => null;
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
