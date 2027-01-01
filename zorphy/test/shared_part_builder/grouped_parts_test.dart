// RED-first test for issue #1729: a large sealed archetype must emit into N
// grouped part files (`<library>.zorphy.partN.dart`, all `part of` the same
// library) instead of one colocated part, while a small archetype still emits
// a single `<library>.zorphy.dart` byte-identically to the current behavior,
// and an un-migrated library (single directive, large family) fails closed.
//
// On the unfixed tree the shared-part builder writes only `<library>.zorphy.dart`
// and rejects a library that declares grouped directives, so the grouped build
// fails here; after the implementation it writes N grouped parts that partition
// the same generated surface (asserted below).
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:source_gen/source_gen.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

/// Lowered threshold so a modest fixture splits; the option is the same knob
/// consumers set in their build.yaml.
const _threshold = 400;

/// Leaf count of the large fixture — enough generated surface to cross
/// [_threshold] by a wide margin.
const _leafCount = 14;

/// Generous grouped directives the fixture declares; the builder emits the N it
/// computes and every emitted part must be among them (superset tolerated by
/// the directive validation; a real migration declares exactly the emitted set).
const _declaredParts = 200;

/// A large sealed hierarchy: one root, [leafCount] leaves, each with a couple
/// of fields — enough generated surface to cross [_threshold].
String _largeHierarchySource(int leafCount) {
  final buffer = StringBuffer()
    ..write("import 'package:zorphy_annotation/zorphy_annotation.dart';\n");
  for (var i = 1; i <= _declaredParts; i++) {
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
  $leaf({required this.id, required this.payload$i, required this.count$i});
  @override
  final String id;
  final String payload$i;
  final int count$i;
}
''');
  }
  return buffer.toString();
}

/// The same hierarchy but declaring the single colocated part (the pre-#1729
/// shape), used as the surface/determinism baseline.
String _singleDirectiveSource(int leafCount) => _largeHierarchySource(leafCount)
    .replaceAll(
      RegExp(r"part 'nodes\.zorphy\.part\d+\.dart';\n"),
      "part 'nodes.zorphy.dart';\n",
    );

/// Many small sealed hierarchies: each family is well under [_threshold] but
/// the total generated output crosses it — the boundary F1 pins. With a single
/// directive the pre-#1729 behavior (and the documented one) is the single
/// colocated part; only a family over the cap may take the grouped path.
String _manySmallFamiliesSource(int familyCount) {
  final buffer = StringBuffer()
    ..write("import 'package:zorphy_annotation/zorphy_annotation.dart';\n")
    ..write("part 'nodes.zorphy.dart';\n\n");
  for (var i = 0; i < familyCount; i++) {
    final root = '\$Fam$i';
    final leaf = '${root}Leaf';
    buffer.writeln('''
@ZorphyValue()
sealed class $root {
  String get id;
}

@ZorphyValue()
final class $leaf implements $root {
  @override
  final String id;
  const $leaf(this.id);
}
''');
  }
  return buffer.toString();
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir('test/.shared_part_grouped_tmp');
  });
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// Writes `lib/nodes.dart` declaring [partUris] plus empty placeholder part
  /// files so the analyzer resolves the library (the parts are build outputs;
  /// the placeholders exist only for resolution).
  void writeFixture(String source, List<String> partUris) {
    final lib = File('${tempDir.path}/lib/nodes.dart');
    lib.createSync(recursive: true);
    lib.writeAsStringSync(source);
    for (final uri in partUris) {
      File('${tempDir.path}/lib/$uri').writeAsStringSync('');
    }
  }

  Future<Map<String, String>> build(
    String source,
    List<String> partUris, {
    required int threshold,
  }) async {
    writeFixture(source, partUris);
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
    await zorphySharedPartBuilder(
      BuilderOptions({'grouped_part_threshold': threshold}),
    ).build(buildStep);
    return buildStep.written;
  }

  /// Top-level declaration source slices, sorted — the generated surface.
  List<String> declarationSlices(String source) {
    final unit = parseString(content: source).unit;
    final slices = [
      for (final d in unit.declarations) source.substring(d.offset, d.end),
    ];
    slices.sort();
    return slices;
  }

  test('large sealed archetype emits N grouped part files, all part of the '
      'same library, partitioning the same generated surface, deterministically', () async {
    final groupedUris = [
      for (var i = 1; i <= _declaredParts; i++) 'nodes.zorphy.part$i.dart',
    ];

    // Reference: the same large hierarchy with the threshold disabled emits the
    // single colocated part (the pre-#1729 surface, current formatting).
    final singleRef = await build(
      _singleDirectiveSource(_leafCount),
      ['nodes.zorphy.dart'],
      threshold: 0, // disabled -> single, current behavior
    );
    expect(singleRef.containsKey('lib/nodes.zorphy.dart'), isTrue);
    final singleSlices = declarationSlices(singleRef['lib/nodes.zorphy.dart']!);

    final written = await build(
      _largeHierarchySource(_leafCount),
      groupedUris,
      threshold: _threshold,
    );

    final partKeys = written.keys.where((k) => k.contains('.part')).toList()
      ..sort();
    expect(
      partKeys,
      hasLength(greaterThan(1)),
      reason: 'no grouped parts emitted',
    );
    expect(
      written.containsKey('lib/nodes.zorphy.dart'),
      isFalse,
      reason: 'a grouped build also wrote the single colocated part',
    );
    final indices = [
      for (final k in partKeys)
        int.parse(RegExp(r'part(\d+)\.dart$').firstMatch(k)!.group(1)!),
    ]..sort();
    expect(
      indices,
      List<int>.generate(indices.length, (i) => i + 1),
      reason: 'grouped parts must be contiguous from part1',
    );
    expect(
      indices.length,
      lessThan(singleSlices.length),
      reason: 'parts must group declarations, not one-part-per-declaration',
    );
    for (final key in partKeys) {
      expect(
        written[key]!,
        contains("part of 'nodes.dart';"),
        reason: '$key is not part of the same library',
      );
      final lines = written[key]!.split('\n').length;
      final declCount = declarationSlices(written[key]!).length;
      if (declCount > 1) {
        // Packable content respects the cap...
        expect(
          lines,
          lessThanOrEqualTo(_threshold),
          reason:
              '$key packs $declCount declarations but is $lines lines '
              '($_threshold cap)',
        );
      }
      // ...a single top-level declaration is atomic and cannot be split
      // further, so it may exceed the cap on its own.
    }

    // Surface unchanged: the union of grouped declarations equals the single
    // part's declarations (same generated surface, partitioned across files).
    final groupedSlices = [
      for (final key in partKeys) ...declarationSlices(written[key]!),
    ]..sort();
    expect(
      groupedSlices,
      singleSlices,
      reason: 'the grouped parts do not partition the single part surface',
    );

    // Deterministic: a second build produces byte-identical parts.
    final second = await build(
      _largeHierarchySource(_leafCount),
      groupedUris,
      threshold: _threshold,
    );
    expect(second, written, reason: 'grouped emission is not deterministic');
  });

  test('small archetype still emits a single <library>.zorphy.dart with the '
      'current header and content at the default threshold', () async {
    const smallSource = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
sealed class \$SmallNode {
  String get id;
}

@ZorphyValue()
final class \$SmallLeaf implements \$SmallNode {
  @override
  final String id;
  final String label;
}
''';
    // Default threshold (4000): a tiny archetype stays single and byte-identical
    // to the current pipeline (header + lint + composer, formatted once).
    final written = await build(smallSource, [
      'nodes.zorphy.dart',
    ], threshold: 4000);

    expect(written.keys, [
      'lib/nodes.zorphy.dart',
    ], reason: 'a small archetype must not emit grouped parts');
    final out = written['lib/nodes.zorphy.dart']!;
    expect(
      out.startsWith(
        "// dart format width=80\npart of 'nodes.dart';\n\n// ignore_for_file: type=lint\n",
      ),
      isTrue,
      reason: 'the single-part header changed',
    );
    expect(out, contains('class SmallNode'));
    expect(out, contains('class SmallLeaf'));
    expect(out.contains('.part'), isFalse);
  });

  test('a large hierarchy with the single directive (un-migrated) fails '
      'closed with migration guidance instead of emitting orphans', () async {
    await expectLater(
      build(_singleDirectiveSource(_leafCount), [
        'nodes.zorphy.dart',
      ], threshold: _threshold),
      throwsA(
        isA<InvalidGenerationSourceError>().having(
          (e) => e.message,
          'message',
          contains('part'),
        ),
      ),
    );
  });

  test('F1: total over cap with every family under cap still emits the single '
      'colocated part — the split trigger is the family over the cap, not the '
      'total', () async {
    // 20 minimal families (each well under the 4000 default cap) whose TOTAL
    // generated output crosses 4000. With the single directive the documented
    // contract is the single colocated part; the buggy total-over-cap planner
    // wrongly took the grouped path and failed closed.
    const familyCount = 20;
    final source = _manySmallFamiliesSource(familyCount);

    // Reference: the same source with grouping disabled is the single part.
    final singleRef = await build(source, ['nodes.zorphy.dart'], threshold: 0);
    expect(singleRef.keys, ['lib/nodes.zorphy.dart']);

    final crossed = await build(
      source,
      ['nodes.zorphy.dart'],
      threshold: 4000, // default cap: every family under it, total over it
    );
    expect(
      crossed.keys,
      ['lib/nodes.zorphy.dart'],
      reason:
          'total-over-cap with no family over the cap must not take the '
          'grouped path (F1 regression)',
    );
    expect(
      crossed['lib/nodes.zorphy.dart'],
      singleRef['lib/nodes.zorphy.dart'],
      reason: 'the single output must be byte-identical to the disabled-threshold build',
    );
  });
}
