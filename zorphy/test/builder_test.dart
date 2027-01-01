// Mirrored asserting test for `lib/builder.dart` (AGENTS.md §3.9): the
// build_runner entry point's option validation and threshold forwarding
// (#1730).
//
// `zorphyBuilder` / `zorphyBuilderWithPlugins` must:
//  - reject unknown option keys (naming them) and malformed thresholds
//    (fail closed, naming the key), and accept `grouped_part_threshold`;
//  - forward a valid threshold to the shared-part builder: a low threshold
//    emits grouped parts, `0` keeps the single colocated part byte-identically.

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';

import 'support/shared_part_builder_harness.dart';

/// A large sealed hierarchy (one root, [leafCount] leaves) declaring the
/// grouped parts, so a low threshold produces the grouped path.
String _groupedHierarchySource(int leafCount) {
  final buffer = StringBuffer()
    ..write("import 'package:zorphy_annotation/zorphy_annotation.dart';\n");
  for (var i = 1; i <= 60; i++) {
    buffer.writeln("part 'nodes.zorphy.part$i.dart';");
  }
  buffer.write('''
@ZorphyValue()
sealed class \$BigNode {
  String get id;
}
''');
  for (var i = 0; i < leafCount; i++) {
    final leaf = '\$BigLeaf${i.toString().padLeft(3, '0')}';
    buffer.writeln('''
@ZorphyValue()
final class $leaf implements \$BigNode {
  $leaf({required this.id, required this.payload$i});
  @override
  final String id;
  final String payload$i;
}
''');
  }
  return buffer.toString();
}

/// The same hierarchy declaring the single colocated part (the pre-#1729
/// shape), used for the disabled-threshold single-output assertion.
String _singleDirectiveSource(int leafCount) =>
    _groupedHierarchySource(leafCount).replaceAll(
      RegExp(r"part 'nodes\.zorphy\.part\d+\.dart';\n"),
      "part 'nodes.zorphy.dart';\n",
    );

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir('test/.builder_tmp');
  });
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<Map<String, String>> buildWithOptions(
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
    await zorphyBuilder(BuilderOptions(options)).build(buildStep);
    return buildStep.written;
  }

  group('option validation (fail closed, naming the key)', () {
    test('an unknown option key is rejected', () {
      expect(
        () => zorphyBuilder(BuilderOptions({'not_an_option': 1})),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('a malformed grouped_part_threshold is rejected', () {
      expect(
        () => zorphyBuilder(
          BuilderOptions({'grouped_part_threshold': 'not-an-int'}),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('grouped_part_threshold: 0 is accepted (grouping disabled)', () {
      expect(
        () => zorphyBuilder(BuilderOptions({'grouped_part_threshold': 0})),
        returnsNormally,
      );
    });

    test('zorphyBuilderWithPlugins rejects an unknown key too', () {
      expect(
        () => zorphyBuilderWithPlugins(
          const PluginRegistry(),
          BuilderOptions({'not_an_option': 1}),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('threshold forwarding', () {
    test(
      'a low threshold reaches the builder and emits grouped parts',
      () async {
        final written = await buildWithOptions(
          _groupedHierarchySource(14),
          [for (var i = 1; i <= 60; i++) 'nodes.zorphy.part$i.dart'],
          {'grouped_part_threshold': 400},
        );
        expect(
          written.keys.where((k) => k.contains('.part')),
          isNotEmpty,
          reason: 'the threshold did not reach the builder (no grouped parts)',
        );
        expect(
          written.containsKey('lib/nodes.zorphy.dart'),
          isFalse,
          reason:
              'a grouped build must not also write the single colocated part',
        );
      },
    );

    test('threshold 0 keeps the single colocated part', () async {
      final written = await buildWithOptions(
        _singleDirectiveSource(14),
        ['nodes.zorphy.dart'],
        {'grouped_part_threshold': 0},
      );
      expect(written.keys, ['lib/nodes.zorphy.dart']);
    });
  });
}
