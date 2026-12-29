// Paired test for lib/src/emission/mock_fixture_emitter/default_seeds.dart
// (AGENTS.md rule 9) — the type-derived default seed derivation.
//
// Covers #1451: a field synthesized for a collection KEY carries
// enumElementTypes but not isEnum/enumValues, so `Map<MyEnum, V>` must seed a
// NON-EMPTY map with an enum key (was: seeded empty). This exercises the
// key-seeding branch of _defaultSeedValue/_structuredSeed through the mock
// fixture emitter.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

const _mapEnumSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

enum MyEnum { alpha, beta, gamma }

@ZorphyValue()
abstract class $MapHolder {
  Map<MyEnum, int> get counts;
}
''';

Future<String> _compose(String source) async {
  final root = Directory('test/.default_seeds_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final parent = fixture.parent;
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(
        path,
      ) as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

String _run(String composed, String body) {
  Directory('example/.dart_tool').createSync(recursive: true);
  final directory =
      Directory('example/.dart_tool')
          .createTempSync('default_seeds_')
          .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

void main() {
$body
}
''');
  final result = Process.runSync(
    Platform.resolvedExecutable,
    ['run', file.path],
    workingDirectory: 'example',
  );
  final output = '${result.stdout}\n${result.stderr}';
  if (result.exitCode != 0) fail('program failed:\n$output');
  return output;
}

void main() {
  group('Map<Enum, V> seeds non-empty via enumElementTypes (#1451)', () {
    test('Map<MyEnum, int> seeds a non-empty map with an enum key', () async {
      final composed = await _compose(_mapEnumSource);
      // The composer does not emit the plain `enum MyEnum` (not a Zorphy
      // node), so the program declares it alongside the generated body.
      final out = _run('enum MyEnum { alpha, beta, gamma }\n$composed', '''
final m = MapHolderMockData.single(seed: 0).counts;
if (m.isEmpty) {
  print('MAP_IS_EMPTY');
} else {
  print('MAP_IS_FILLED keys=\${m.keys.map((e) => e.name).join(',')}');
}
''');
      expect(
        out.contains('MAP_IS_FILLED'),
        isTrue,
        reason:
            'Map<MyEnum, int> must seed a non-empty map with an enum key '
            '(enumElementTypes must be propagated). Output:\n$out',
      );
      expect(
        out.contains('MAP_IS_EMPTY'),
        isFalse,
        reason: 'the seeded Map<MyEnum, int> must not be empty. Output:\n$out',
      );
    });
  });
}
