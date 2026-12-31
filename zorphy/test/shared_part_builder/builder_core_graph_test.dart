// Paired test for zorphy/lib/src/shared_part_builder/builder_core_graph.dart —
// the per-session package graph (_packageGraph/_packageGraphCache/
// _enumerateLibGraph/_withLibrary/_buildEdges/_samePackageClosure/
// _topmostLocalRoots) and the _PkgGraph value type, plus the top-level
// _isGeneratedPart/_resolveLibrary/_hierarchyComponent helpers.
//
// The class is library-private; the graph is observed through the root builder
// and SharedPartCacheDebug.packageGraphLibrariesFor. A source this PR adds under
// lib/ carries its mirrored asserting test (AGENTS.md §3.9).

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_graph_tmp');
  });
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void write(String name, String content) {
    final f = File('${tempDir.path}/$name');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  /// Builds [inputPath] (package-relative, e.g. 'lib/nodes.dart' or
  /// 'test/input.dart') with a resolver over [libs] and the fixture root as the
  /// package config, so the package graph enumerates the FIXTURE lib/ and
  /// [inputPath] — outside lib/ when it is a test/ input — is added via
  /// _withLibrary so its hierarchy still resolves.
  Future<String> buildInput(List<LibraryElement> libs, String inputPath) async {
    final byId = <AssetId, LibraryElement>{};
    for (final l in libs) {
      byId[AssetId('test_pkg', 'lib/${l.uri.pathSegments.last}')] = l;
      byId[AssetId('test_pkg', l.uri.pathSegments.last)] = l;
    }
    final buildStep = CapturingBuildStep(
      MultiLibraryResolver(byId),
      {inputPath: 'd1'},
      inputId: AssetId('test_pkg', inputPath),
      packageConfig: PackageConfig([
        Package('test_pkg', Uri.directory(tempDir.path)),
      ]),
    );
    await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
    final outKey =
        '${inputPath.substring(0, inputPath.length - '.dart'.length)}.zorphy.dart';
    if (!buildStep.written.containsKey(outKey)) {
      throw StateError('no output at $outKey');
    }
    return buildStep.written[outKey]!;
  }

  test('the package graph is scoped per analysis session (#1438)', () async {
    // lib/nodes.dart declares the base; lib/extra.dart (added between builds)
    // declares a cross-library subtype. The graph is cached per (session, root);
    // a new session must not observe the previous session's graph.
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

    final s1Libs = await resolveLibrariesFromSession('${tempDir.path}/lib', [
      'nodes.dart',
    ]);
    await buildInput(s1Libs, 'lib/nodes.dart');
    final s1 = s1Libs.first.session;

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
    await buildInput(s2Libs, 'lib/nodes.dart');
    final s2 = s2Libs.first.session;

    // The graph extension's per-session Expando: S2 sees extra.dart, S1 does not.
    expect(
      SharedPartCacheDebug.packageGraphLibrariesFor(
        s2,
        tempDir.path,
      ).any((uri) => uri.endsWith('lib/extra.dart')),
      isTrue,
      reason: 'the new session S2 did not get a fresh _PkgGraph (missing extra.dart)',
    );
    expect(
      SharedPartCacheDebug.packageGraphLibrariesFor(
        s1,
        tempDir.path,
      ).any((uri) => uri.endsWith('lib/extra.dart')),
      isFalse,
      reason: 'S1 graph leaked extra.dart from the S2 build',
    );
  });

  test('the graph enumerates lib/ but filters generated parts', () async {
    // A non-generated helper (imported by the input) and a generated part
    // (foo.g.dart) both sit in lib/. The graph must include the sources and
    // exclude the generated file via _isGeneratedPart/_enumerateLibGraph. The
    // test resolver only knows the libs it is given, so both are resolved.
    write('lib/nodes.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'helpers.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
''');
    write('lib/helpers.dart', '''
String describe() => 'node';
''');
    write('lib/foo.g.dart', '// generated stub, must not enter the graph\n');

    final libs = await resolveLibrariesFromSession('${tempDir.path}/lib', [
      'nodes.dart',
      'helpers.dart',
    ]);
    await buildInput(libs, 'lib/nodes.dart');
    final session = libs.first.session;

    final graphUris = SharedPartCacheDebug.packageGraphLibrariesFor(
      session,
      tempDir.path,
    );
    expect(
      graphUris.any((uri) => uri.endsWith('lib/nodes.dart')),
      isTrue,
      reason: 'the input library is missing from the graph',
    );
    expect(
      graphUris.any((uri) => uri.endsWith('lib/helpers.dart')),
      isTrue,
      reason: 'the same-package helper is missing from the graph enumeration',
    );
    expect(
      graphUris.any((uri) => uri.endsWith('lib/foo.g.dart')),
      isFalse,
      reason: 'a generated .g.dart leaked into the package graph',
    );
  });
}
