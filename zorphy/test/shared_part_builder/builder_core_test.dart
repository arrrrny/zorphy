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

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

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
    final root = await resolve('nodes.dart');
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/nodes.dart': 'd1',
    });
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
}
