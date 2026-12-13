// arrrrny/zorphy#1019 (fixes arrrrny/zuraffa#2433): Zorphy claims
// `.zorphy.dart` EXCLUSIVELY.
//
// `.g.dart` is source_gen's combining-builder extension. A library that runs
// both zorphy and json_serializable keeps `part '<name>.zorphy.dart';` AND
// `part '<name>.g.dart';`, and the two builders must claim disjoint outputs or
// build_runner reports a conflicting-output error. These tests pin that at the
// three places the claim is declared: the builder's `buildExtensions`, the
// build.yaml builder entry, and the real builder's written asset ids.

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';
import 'package:zorphy/builder.dart';

import '../support/shared_part_builder_harness.dart';

/// Locates the zorphy package's build.yaml whether the suite runs from the
/// package root (CI) or the repository root.
File _buildYaml() {
  var dir = Directory.current;
  for (var i = 0; i < 4; i++) {
    final direct = File('${dir.path}/build.yaml');
    if (direct.existsSync()) return direct;
    final nested = File('${dir.path}/zorphy/build.yaml');
    if (nested.existsSync()) return nested;
    dir = dir.parent;
  }
  throw StateError('build.yaml not found from ${Directory.current.path}');
}

void main() {
  group('Zorphy claims .zorphy.dart exclusively (#1019)', () {
    test('the builder declares no .g.dart output', () {
      final extensions = zorphyBuilder(BuilderOptions.empty).buildExtensions;
      expect(extensions, {
        '.dart': ['.zorphy.dart'],
      });
    });

    test(
      'build.yaml claims no .g.dart and does not disable combining_builder',
      () {
        final yaml = loadYaml(_buildYaml().readAsStringSync()) as YamlMap;
        final builders = yaml['builders'] as YamlMap;
        final zorphy = builders['zorphy'] as YamlMap;
        expect(zorphy['build_extensions'], {
          '.dart': ['.zorphy.dart'],
        });

        final targets = yaml['targets'] as YamlMap;
        final defaultTarget = targets[r'$default'] as YamlMap;
        final targetBuilders = defaultTarget['builders'] as YamlMap;
        expect(
          targetBuilders.containsKey('source_gen|combining_builder'),
          isFalse,
          reason:
              'combining_builder must be free to own .g.dart now that Zorphy '
              'does not (zuraffa#2433)',
        );
      },
    );

    test('a library with both Zorphy and json_serializable writes only '
        '.zorphy.dart', () async {
      final tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_tmp');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      File('${tempDir.path}/nodes.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n"
        "part 'nodes.g.dart';\n\n"
        r'@ZorphyValue()'
        '\n'
        r'abstract class $Shape {'
        '\n'
        '  String get id;\n'
        '}\n\n'
        r'@JsonSerializable()'
        '\n'
        'class Dto {\n'
        '  final int value;\n'
        '  Dto(this.value);\n'
        '}\n',
      );
      final LibraryElement root = await resolveSharedPartRoot(
        tempDir.path,
        'nodes.dart',
      );
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });

      await zorphyBuilder(BuilderOptions.empty).build(buildStep);

      expect(
        buildStep.written.keys,
        ['lib/nodes.zorphy.dart'],
        reason:
            'Zorphy must never write .g.dart: it would collide with '
            'combining_builder (zuraffa#2433)',
      );
    });
    test(
      'a local hierarchy emits each class once from its local root',
      () async {
        final tempDir = makeSharedPartFixtureDir(
          'test/.shared_part_builder_tmp',
        );
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });
        File('${tempDir.path}/nodes.dart').writeAsStringSync(
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "part 'nodes.zorphy.dart';\n\n"
          '@ZorphyValue()\n'
          r'abstract class $Base {'
          '\n'
          '  String get id;\n'
          '}\n\n'
          '@ZorphyValue()\n'
          r'abstract class $Child extends $Base {'
          '\n'
          '  String get extra;\n'
          '}\n',
        );
        final LibraryElement root = await resolveSharedPartRoot(
          tempDir.path,
          'nodes.dart',
        );
        final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
          'lib/nodes.dart': 'd1',
        });

        await zorphyBuilder(BuilderOptions.empty).build(buildStep);

        final output = buildStep.written.values.single;
        // The child is reached through the base's graph, never emitted as a
        // second local root (a swapped parent/child walk recurses forever).
        expect(
          RegExp(r'^class ChildMockData\b', multiLine: true).allMatches(output),
          hasLength(1),
        );
        expect(
          RegExp(r'^class BaseMockData\b', multiLine: true).allMatches(output),
          hasLength(1),
        );
      },
    );
  });
}
