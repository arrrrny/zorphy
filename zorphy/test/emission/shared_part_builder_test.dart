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

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';
import 'package:zorphy/builder.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/shared_part_builder.dart';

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
      // The grouped `.zorphy.partN.dart` outputs (#1729) are Zorphy's own and
      // expected; the #1019 guarantee is that NOTHING else is claimed —
      // above all no `.g.dart`, which belongs to source_gen's combining
      // builder (zuraffa#2433).
      expect(
        zorphyBuilder(BuilderOptions.empty).buildExtensions,
        {
          '.dart': [
            '.zorphy.dart',
            for (var i = 1; i <= kMaxGroupedParts; i++) '.zorphy.part$i.dart',
          ],
        },
      );
    });

    test(
      'build.yaml claims no .g.dart and does not disable combining_builder',
      () {
        final yaml = loadYaml(_buildYaml().readAsStringSync()) as YamlMap;
        final builders = yaml['builders'] as YamlMap;
        final zorphy = builders['zorphy'] as YamlMap;
        // Same allow-list as the builder (#1729 grouped parts), no `.g.dart`.
        expect(zorphy['build_extensions'], {
          '.dart': [
            '.zorphy.dart',
            for (var i = 1; i <= kMaxGroupedParts; i++) '.zorphy.part$i.dart',
          ],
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
        "import 'package:json_annotation/json_annotation.dart';\n"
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

  group('visibleMockContracts', () {
    late Directory tempDir;

    setUp(() {
      tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_tmp');
    });
    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    void write(String name, String content) =>
        File('${tempDir.path}/$name').writeAsStringSync(content);

    void writeModels() {
      write(
        'models.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'models.zorphy.dart';\n\n"
            '@ZorphyValue()\n'
            r'abstract class $LoadPhase {'
            '\n'
            '  String get name;\n'
            '}\n',
      );
      write('models.zorphy.dart', "part of 'models.dart';\n");
    }

    Future<PolymorphicIr> irOf(LibraryElement root) async {
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });
      return resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
    }

    Future<LibraryElement> resolveIn(Directory dir, String fileName) async {
      final path = '${dir.path}/$fileName';
      final collection = AnalysisContextCollection(includedPaths: [dir.path]);
      final resolved =
          await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult;
      return resolved.element;
    }

    /// Resolves models.dart once, then each consumer name -> its visibility.
    Future<Set<String>> visibleFor(String consumerFile) async {
      writeModels();
      final root = await resolveIn(tempDir, 'models.dart');
      final ir = await irOf(root);
      final consumer = await resolveIn(tempDir, consumerFile);
      return visibleMockContracts(consumer, ir);
    }

    test('a plain import keeps the contract visible', () async {
      write('plain.dart', "import 'models.dart';\n");
      expect(await visibleFor('plain.dart'), contains('LoadPhase'));
    });

    test('a show that lists the MockData keeps it visible among several '
        'shown names', () async {
      write(
        'show_mock.dart',
        "import 'models.dart' show LoadPhase, LoadPhaseMockData;\n",
      );
      expect(await visibleFor('show_mock.dart'), contains('LoadPhase'));
    });

    test('a show that hides the MockData hides the contract', () async {
      write('show_class.dart', "import 'models.dart' show LoadPhase;\n");
      expect(await visibleFor('show_class.dart'), isNot(contains('LoadPhase')));
    });

    test('a hide of the MockData hides the contract', () async {
      write('hide_mock.dart', "import 'models.dart' hide LoadPhaseMockData;\n");
      expect(await visibleFor('hide_mock.dart'), isNot(contains('LoadPhase')));
    });

    test('an export chain carries the MockData to the importer', () async {
      write('reexport.dart', "export 'models.dart';\n");
      write('reexport_consumer.dart', "import 'reexport.dart';\n");
      expect(await visibleFor('reexport_consumer.dart'), contains('LoadPhase'));
    });

    test('a hide on the export chain hides the contract', () async {
      write(
        'reexport_hide.dart',
        "export 'models.dart' hide LoadPhaseMockData;\n",
      );
      write('reexport_hide_consumer.dart', "import 'reexport_hide.dart';\n");
      expect(
        await visibleFor('reexport_hide_consumer.dart'),
        isNot(contains('LoadPhase')),
      );
    });
  });

  // arrrrny/zorphy#1142: a field whose wire type is declared in a sibling
  // library must still be classified as a nested node when that sibling is
  // only reachable through a barrel EXPORT. In a real build the sibling's
  // generated part is an output of the same build phase, so it is not
  // readable while this library resolves and the type arrives as an
  // InvalidType; the resolved archetype graph is then the only signal left.
  group('sibling-declared wire type through an export', () {
    late Directory tempDir;

    setUp(() {
      tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_tmp');
    });
    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    void write(String name, String content) =>
        File('${tempDir.path}/$name').writeAsStringSync(content);

    test('the field encodes and decodes through the sibling codec', () async {
      write(
        'sibling.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'sibling.zorphy.dart';\n\n"
            '@ZorphyValue()\n'
            r'abstract class $Sibling {'
            '\n'
            '  String get id;\n'
            '}\n',
      );
      write('barrel.dart', "export 'sibling.dart';\n");
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'barrel.dart';\n"
            "part 'nodes.zorphy.dart';\n\n"
            '@ZorphyEntity(principalKey: #id)\n'
            r'abstract class $Holder {'
            '\n'
            '  String get id;\n'
            '  Sibling get sibling;\n'
            '}\n',
      );
      // sibling.zorphy.dart is deliberately NOT written: a same-phase output
      // is unreadable, which is exactly the state a real build resolves in.

      final root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });

      await zorphyBuilder(BuilderOptions.empty).build(buildStep);

      final output = buildStep.written.values.single;
      expect(
        output,
        contains(
          "map['sibling'] = this.sibling.toWire("
          'depth: depth + 1, maxDepth: maxDepth);',
        ),
        reason: 'the encoder must not write the live object onto the wire',
      );
      expect(
        output,
        contains('Sibling.fromWire('),
        reason: 'the decoder must use the sibling own boundary codec',
      );
    });
  });
}
