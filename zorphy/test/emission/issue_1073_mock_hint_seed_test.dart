// Regression for arrrrny/zorphy#1073: a `@ZorphyMock` hint could not seed a
// field whose type has no type-derived seed (a concrete union root), and no
// source annotation ever reached `emit(mockSeeds:)`.
//
// Two defects are pinned here:
//
//   * a field typed as the CONCRETE union root (`LoadPhase`, not the
//     `$LoadPhase` contract) was unseedable, so the whole `MockData` builder
//     threw `Unsupported operation: … has no seedable value: loadPhase is
//     LoadPhase, which this emitter cannot seed`;
//   * the builder never read a `@ZorphyMock` annotation off the source, so the
//     hint could never be supplied in the first place.
//
// Both run through the REAL pipeline (analyzer → HierarchyResolver →
// ArchetypeComposer), and the composed library is EXECUTED, because the
// defect only shows up at runtime: the emitter happily produced
// `throw UnsupportedError(...)` and every `contains(...)` assertion on the
// fragment passed.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

/// A union root, its variants, and an entity carrying the CONCRETE root as a
/// field plus a `@ZorphyMock` hint on a String field.
const _source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyUnion(discriminator: 'phaseKind')
abstract class $LoadPhase {
  factory $LoadPhase.loading() = $LoadPhaseLoading;
  factory $LoadPhase.ready(int percent) = $LoadPhaseReady;
}

class $LoadPhaseLoading implements $LoadPhase {
  const $LoadPhaseLoading();
}

class $LoadPhaseReady implements $LoadPhase {
  final int percent;
  const $LoadPhaseReady(this.percent);
}

@ZorphyEntity(principalKey: #id)
abstract class $ProbeDoc {
  String get id;

  @ZorphyMock(preset: 'email')
  String get email;

  LoadPhase get loadPhase;
}
''';

Future<String> _compose(String source) async {
  final root = Directory('test/.issue_1073_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

/// Runs [composed] as a program inside `example/` (so `package:` URIs resolve)
/// and returns its combined stdout+stderr.
String _run(String composed) {
  final directory = Directory('example/.dart_tool')
      .createTempSync('issue_1073_program_')
      .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

void main() {
  final doc = ProbeDocMockData.single(seed: 1);
  print('id=\${doc.id}');
  print('email=\${doc.email}');
  print('phase=\${doc.loadPhase.runtimeType}');
  final many = ProbeDocMockData.list(count: 3);
  print('list=\${many.map((e) => e.loadPhase.runtimeType).join(',')}');
}
''');
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    file.path,
  ], workingDirectory: 'example');
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  return output;
}

void main() {
  test('a concrete union root field seeds through its own MockData', () async {
    final output = _run(await _compose(_source));

    expect(
      output,
      isNot(contains('has no seedable value')),
      reason: 'the reported symptom: a concrete union root is unseedable',
    );
    expect(output, contains('phase=LoadPhase'));
    expect(
      output,
      anyOf(contains('list=LoadPhaseLoading'), contains('list=LoadPhaseReady')),
    );
  });

  test('a source @ZorphyMock hint reaches the emitter', () async {
    final output = _run(await _compose(_source));

    expect(output, contains('email=email@example.com'));
  });
}
