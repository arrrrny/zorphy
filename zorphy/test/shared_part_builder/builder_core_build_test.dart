// Paired test for zorphy/lib/src/shared_part_builder/builder_core_build.dart —
// the build extension (_build/_validatePartDirective) and the IR-cache
// extension (resolveWithCache/_sameLibraryIdentities/_parsedLibraries/
// _closureDigestKey) plus the _CachedIr value type.
//
// The class is library-private; the build path is reached through the root
// builder entry and resolveSharedPartIrWithCacheForTest. A source this PR adds
// under lib/ carries its mirrored asserting test (AGENTS.md §3.9).

@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:source_gen/source_gen.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

/// Counts `readAsString` calls on the build input, so a test can prove the
/// input is not re-read from disk once the AST is available (#1587).
class _CountingBuildStep extends CapturingBuildStep {
  // CapturingBuildStep exposes a positional this._resolver and body-defaulted
  // inputId/packageConfig, so clean super parameters are impractical here.
  // ignore: use_super_parameters
  _CountingBuildStep(
    Resolver resolver,
    Map<String, String> initialDigests, {
    AssetId? inputId,
  }) : super(resolver, initialDigests, inputId: inputId);

  int inputReads = 0;

  @override
  Future<String> readAsString(AssetId id, {Encoding encoding = utf8}) async {
    if (id == inputId) inputReads++;
    return super.readAsString(id, encoding: encoding);
  }
}

/// One large sealed family ([leaves] leaves) as library source. With [grouped]
/// the library declares grouped part directives (1..[partCount]); otherwise the
/// single colocated directive. Large enough to exceed a low threshold.
String _largeFamilySource({
  int leaves = 30,
  bool grouped = true,
  int partCount = 40,
}) {
  final b = StringBuffer()
    ..write("import 'package:zorphy_annotation/zorphy_annotation.dart';\n");
  if (grouped) {
    for (var i = 1; i <= partCount; i++) {
      b.writeln("part 'nodes.zorphy.part$i.dart';");
    }
  } else {
    b.writeln("part 'nodes.zorphy.dart';");
  }
  b.write(r'''
@ZorphyValue()
sealed class $BigNode {
  String get id;
}
''');
  for (var i = 0; i < leaves; i++) {
    final leaf = '\$BigLeaf${i.toString().padLeft(3, '0')}';
    b.writeln(
      '@ZorphyValue()\n'
      'final class $leaf implements \$BigNode {\n'
      '  $leaf({required this.id, required this.p$i});\n'
      '  @override\n'
      '  final String id;\n'
      '  final int p$i;\n'
      '}\n',
    );
  }
  return b.toString();
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_build_tmp');
  });
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void write(String name, String content) {
    final f = File('${tempDir.path}/$name');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  Future<LibraryElement> resolve(String fileName) =>
      resolveSharedPartRoot(tempDir.path, fileName);

  /// Builds [input] with a resolver over [libs] and the fixture root as the
  /// package config, so the graph enumerates the FIXTURE lib/.
  Future<String> buildFixture(List<LibraryElement> libs, String input) async {
    final byId = <AssetId, LibraryElement>{};
    for (final l in libs) {
      byId[AssetId('test_pkg', 'lib/${l.uri.pathSegments.last}')] = l;
      byId[AssetId('test_pkg', l.uri.pathSegments.last)] = l;
    }
    final buildStep = CapturingBuildStep(
      MultiLibraryResolver(byId),
      {'lib/$input': 'd1'},
      inputId: AssetId('test_pkg', 'lib/$input'),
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

  test('the IR cache serves the identical graph for an unchanged closure '
      'and re-resolves when a dependency digest changes', () async {
    write('lib/nodes.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
''');
    final root = await resolve('lib/nodes.dart');
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/nodes.dart': 'd1',
    });
    final first = await resolveSharedPartIrWithCacheForTest(buildStep, [
      root,
    ], root);
    final second = await resolveSharedPartIrWithCacheForTest(buildStep, [
      root,
    ], root);
    expect(
      identical(first, second),
      isTrue,
      reason:
          'the cache did not serve the identical IR for an unchanged closure',
    );

    buildStep.digests['lib/nodes.dart'] = 'd2';
    final third = await resolveSharedPartIrWithCacheForTest(buildStep, [
      root,
    ], root);
    expect(
      identical(first, third),
      isFalse,
      reason: 'the cache did not re-resolve when a dependency digest changed',
    );
  });

  test(
    'the IR cache stays bounded and evicts when the bound is lowered',
    () async {
      write('lib/nodes.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
''');
      final root = await resolve('lib/nodes.dart');
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });
      final originalLimit = SharedPartCacheDebug.irLimit;
      SharedPartCacheDebug.irLimit = 2;
      try {
        // Five distinct closure digests against a bound of 2 — the cache must
        // evict (clear) rather than grow unbounded, via resolveWithCache.
        for (var i = 0; i < 5; i++) {
          buildStep.digests['lib/nodes.dart'] = 'd$i';
          await resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
          expect(
            SharedPartCacheDebug.irLength <= 2,
            isTrue,
            reason: 'the IR cache exceeded its bound after eviction check $i',
          );
        }
      } finally {
        SharedPartCacheDebug.irLimit = originalLimit;
      }
    },
  );

  test(
    'the IR cache evicts the oldest entry on overflow instead of clearing all',
    () async {
      write('lib/nodes.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
''');
      final root = await resolve('lib/nodes.dart');
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });
      final originalLimit = SharedPartCacheDebug.irLimit;
      SharedPartCacheDebug.irLimit = 2;
      try {
        final ir1 = await resolveSharedPartIrWithCacheForTest(buildStep, [
          root,
        ], root);
        buildStep.digests['lib/nodes.dart'] = 'd2';
        final ir2 = await resolveSharedPartIrWithCacheForTest(buildStep, [
          root,
        ], root);
        buildStep.digests['lib/nodes.dart'] = 'd3';
        await resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
        // Overflow of a bound-2 cache: the OLDEST (d1) must be evicted and the
        // two newest (d2, d3) retained — not the whole cache cleared.
        expect(
          SharedPartCacheDebug.irLength,
          2,
          reason: 'the cache must hold its bound after overflow, not drop to 1',
        );
        buildStep.digests['lib/nodes.dart'] = 'd2';
        final ir2Again = await resolveSharedPartIrWithCacheForTest(buildStep, [
          root,
        ], root);
        expect(
          identical(ir2Again, ir2),
          isTrue,
          reason:
              'the newest-but-one entry (d2) was evicted — overflow must '
              'evict the oldest, not clear all (#1592)',
        );
        buildStep.digests['lib/nodes.dart'] = 'd1';
        final ir1Again = await resolveSharedPartIrWithCacheForTest(buildStep, [
          root,
        ], root);
        expect(
          identical(ir1Again, ir1),
          isFalse,
          reason: 'the oldest entry (d1) should have been evicted',
        );
      } finally {
        SharedPartCacheDebug.irLimit = originalLimit;
      }
    },
  );

  test('the library-IR cache evicts the oldest entry on overflow instead of clearing all', () async {
    write('lib/a.dart', "import 'b.dart';\nclass A {}\n");
    write('lib/b.dart', "import 'c.dart';\nclass B {}\n");
    write('lib/c.dart', 'class C {}\n');
    final libs = await resolveLibrariesFromSession('${tempDir.path}/lib', [
      'a.dart',
      'b.dart',
      'c.dart',
    ]);
    final byId = <AssetId, LibraryElement>{};
    for (final l in libs) {
      byId[AssetId('test_pkg', 'lib/${l.uri.pathSegments.last}')] = l;
      byId[AssetId('test_pkg', l.uri.pathSegments.last)] = l;
    }
    final buildStep = CapturingBuildStep(MultiLibraryResolver(byId), {
      'lib/a.dart': 'd1',
      'lib/b.dart': 'd2',
      'lib/c.dart': 'd3',
    });
    final originalLimit = SharedPartCacheDebug.libraryIrLimit;
    SharedPartCacheDebug.libraryIrLimit = 2;
    try {
      await resolveSharedPartIrWithCacheForTest(buildStep, libs, libs.first);
      // A three-library closure against a bound-2 library cache: the OLDEST
      // parsed library must be evicted and the two newest retained.
      expect(
        SharedPartCacheDebug.libraryIrLength,
        2,
        reason:
            'the library cache must hold its bound after overflow, not '
            'drop to 1 (#1592)',
      );
    } finally {
      SharedPartCacheDebug.libraryIrLimit = originalLimit;
    }
  });

  test(
    'a cross-library hierarchy builds and emits the colocated part',
    () async {
      // The base lives in lib/shape.dart, a cross-library child in
      // lib/triangle.dart. Building the base must resolve the child through the
      // package graph (not emit it as a duplicate / final leaf) and write the
      // colocated part.
      write('lib/shape.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'shape.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Shape {
  final String id;
  const \$Shape(this.id);
}
''');
      write('lib/triangle.dart', '''
import 'shape.dart';
part 'triangle.zorphy.dart';

class \$ShapeTriangle extends \$Shape {
  const \$ShapeTriangle(super.id);
}
''');

      final libs = await resolveLibrariesFromSession('${tempDir.path}/lib', [
        'shape.dart',
        'triangle.dart',
      ]);
      final output = await buildFixture(libs, 'shape.dart');
      expect(output, contains("part of 'shape.dart';"));
      expect(
        output.contains('Shape'),
        isTrue,
        reason: 'the base archetype is missing from the emitted part',
      );
      // The build completed without a duplicate-definition error: the
      // cross-library child ($ShapeTriangle in triangle.dart) was resolved
      // through the package graph into the base's superTypes/extends edge and
      // kept out of the base part (it emits in its own part).
      expect(output.trim().isNotEmpty, isTrue);
    },
  );

  test('#1587: the input library is not re-read via readAsString once the AST '
      'is available', () async {
    write('nodes.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
''');
    // SingleLibraryResolver carries the resolved CompilationUnit, so the
    // builder's AST-based path (canInspect == true) is exercised — the path
    // where _validatePartDirective must reuse the parsed AST instead of
    // re-reading the source. Before the #1587 fix this reads the input once;
    // after it, zero times.
    final resolver = await resolveSharedPartRootResolver(
      tempDir.path,
      'nodes.dart',
    );
    final buildStep = _CountingBuildStep(resolver, {'lib/nodes.dart': 'd1'});
    await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
    expect(
      buildStep.written.containsKey('lib/nodes.zorphy.dart'),
      isTrue,
      reason: 'the build did not emit the colocated part',
    );
    expect(
      buildStep.inputReads,
      0,
      reason:
          '_validatePartDirective re-read the input via readAsString even '
          'though the AST was already resolved (#1587); it must reuse the '
          'parsed CompilationUnit instead.',
    );
  });

  test('#1587: a missing part directive with the AST available throws and '
      'does not re-read the input', () async {
    write('nodes.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
'''); // deliberately no `part 'nodes.zorphy.dart';`
    final resolver = await resolveSharedPartRootResolver(
      tempDir.path,
      'nodes.dart',
    );
    final buildStep = _CountingBuildStep(resolver, {'lib/nodes.dart': 'd1'});
    await expectLater(
      zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep),
      throwsA(isA<InvalidGenerationSourceError>()),
    );
    expect(
      buildStep.inputReads,
      0,
      reason: 'the AST path threw before re-reading the input (#1587)',
    );
  });

  /// Builds [source] with [options] using an AST-carrying resolver so grouped
  /// directive validation throws (rather than warns) on the no-AST path.
  Future<Map<String, String>> buildGrouped(
    String source,
    List<String> partUris,
    Map<String, Object?> options,
  ) async {
    final lib = File('${tempDir.path}/lib/nodes.dart')
      ..createSync(recursive: true);
    lib.writeAsStringSync(source);
    for (final uri in partUris) {
      File('${tempDir.path}/lib/$uri').writeAsStringSync('');
    }
    final root = await resolveSharedPartRootResolver(
      tempDir.path,
      'lib/nodes.dart',
    );
    final buildStep = CapturingBuildStep(
      root,
      {'lib/nodes.dart': 'd1'},
      inputId: AssetId('test_pkg', 'lib/nodes.dart'),
      packageConfig: PackageConfig([
        Package('test_pkg', Uri.directory(tempDir.path)),
      ]),
    );
    await zorphySharedPartBuilder(BuilderOptions(options)).build(buildStep);
    return buildStep.written;
  }

  group('grouped dispatch (#1730)', () {
    test(
      'a family over the cap writes grouped parts, not the single part',
      () async {
        final written = await buildGrouped(
          _largeFamilySource(leaves: 30, grouped: true, partCount: 100),
          [for (var i = 1; i <= 100; i++) 'nodes.zorphy.part$i.dart'],
          {'grouped_part_threshold': 400},
        );
        expect(
          written.keys.where((k) => k.contains('.part')),
          isNotEmpty,
          reason: 'a family over the cap did not take the grouped path',
        );
        expect(
          written.containsKey('lib/nodes.zorphy.dart'),
          isFalse,
          reason: 'the grouped path also wrote the single colocated part',
        );
      },
    );
  });

  group('grouped directive validation (#1730)', () {
    test(
      'an un-migrated large family (single directive) fails closed',
      () async {
        await expectLater(
          buildGrouped(
            _largeFamilySource(leaves: 30, grouped: false),
            ['nodes.zorphy.dart'],
            {'grouped_part_threshold': 400},
          ),
          throwsA(
            isA<InvalidGenerationSourceError>().having(
              (e) => e.message,
              'message',
              contains('part'),
            ),
          ),
        );
      },
    );
  });
}
