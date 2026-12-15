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
import 'package:zorphy/builder.dart';

const _packageName = 'zorphy_emitter_smoke_probe';

Future<void> main(List<String> args) async {
  final fileName = args.isEmpty ? 'zuraffa_shapes.dart' : args.first;
  final libDir = Directory('lib').absolute.path;
  final libraryPath = '$libDir/$fileName';

  final collection = AnalysisContextCollection(includedPaths: [libDir]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;

  final inputId = AssetId(_packageName, 'lib/$fileName');
  final step = _DiskBuildStep(
    _SingleLibraryResolver(resolved.element),
    inputId,
  );
  final builder = zorphyBuilder(BuilderOptions.empty);
  await builder.build(step);

  final written = step.written;
  if (written.isEmpty) {
    stderr.writeln('emitter smoke: the builder wrote no shared part');
    exit(1);
  }
  for (final entry in written.entries) {
    final file = File(entry.key)..createSync(recursive: true);
    file.writeAsStringSync(entry.value);
    stdout.writeln(
      'emitter smoke: wrote ${entry.key} (${entry.value.length} bytes)',
    );
  }
}

class _DiskBuildStep implements BuildStep {
  _DiskBuildStep(this._resolver, this.inputId);

  final Resolver _resolver;

  @override
  final AssetId inputId;

  final Map<String, String> written = {};

  @override
  Resolver get resolver => _resolver;

  @override
  Future<LibraryElement> get inputLibrary async => resolver.libraryFor(inputId);

  @override
  Iterable<AssetId> get allowedOutputs => [
    inputId.changeExtension('.zorphy.dart'),
  ];

  @override
  Future<bool> canRead(AssetId id) async => true;

  @override
  Future<Digest> digest(AssetId id, {bool track = true}) async =>
      Digest(utf8.encode(id.path));

  @override
  Stream<AssetId> findAssets(Glob glob) => const Stream.empty();

  @override
  Future<T> fetchResource<T>(Resource<T> resource) async {
    throw UnsupportedError('No resource manager in the emitter smoke');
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

class _SingleLibraryResolver implements Resolver {
  _SingleLibraryResolver(this.root);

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
      AssetId(_packageName, 'lib/zuraffa_shapes.dart');
}
