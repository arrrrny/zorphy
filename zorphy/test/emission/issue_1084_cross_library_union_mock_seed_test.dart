// Regression for arrrrny/zorphy#1084: a required field typed as a union root
// declared in ANOTHER library could not be seeded.
//
// `MockFixtureEmitter` decides a field is seedable through `knownContracts`,
// and `ArchetypeComposer._mockContracts` built that set from the library being
// emitted only (`ir.roots` after the shared-part builder's local filter). A
// union root declared in an imported library is therefore absent, so the
// entity's `MockData.single()` threw
//
//   Unsupported operation: ProbeDocMockData has no seedable value:
//     loadPhase is LoadPhase, which this emitter cannot seed
//
// even though `LoadPhaseMockData` is emitted by the union library's own part
// and is importable wherever `LoadPhase` is.
//
// This test resolves two real libraries (union + entity) in one analyzer
// context, composes each library the way `_ZorphySharedPartBuilder` does
// (local roots only, top-level surfaces scoped to local nodes), then RUNS the
// two composed parts as a program: the defect is only visible at runtime.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _unionSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'load_phase.zorphy.dart';

@ZorphyUnion()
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
''';

const _entitySource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'load_phase.dart';

part 'probe_doc.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $ProbeDoc {
  String get id;

  @ZorphyMock(preset: 'email')
  String get email;

  LoadPhase get loadPhase;
}
''';

/// The composed part body for ONE library of the shared graph, mirroring
/// `_ZorphySharedPartBuilder.build`: re-root at the library's topmost local
/// node and scope the top-level surfaces to the nodes it declares.
String _composeLocal(PolymorphicIr ir, String libraryUri) {
  final prefix = '$libraryUri#';
  bool isLocal(ZorphyNodeIr node) => node.qualifiedName.startsWith(prefix);
  final localRoots = <ZorphyNodeIr>[];
  for (final root in ir.roots) {
    void collect(ZorphyNodeIr node, ZorphyNodeIr? parent) {
      if (isLocal(node) && (parent == null || !isLocal(parent))) {
        localRoots.add(node);
      }
      for (final child in node.directSubTypes) {
        collect(child, node);
      }
    }

    collect(root, null);
  }
  final localNames = <String>{
    for (final node in ir.nodes.values)
      if (isLocal(node)) node.qualifiedName,
  };
  return const ArchetypeComposer().compose(
    PolymorphicIr(
      nodes: ir.nodes,
      roots: localRoots,
      diagnostics: ir.diagnostics,
    ),
    onlyNodeQualNames: localNames,
  );
}

/// Resolves the two fixture libraries, composes both parts, and returns the
/// directory holding the runnable program (already written).
Future<Directory> _composeFixture() async {
  final root = Directory('example/.dart_tool').absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('issue_1084_fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final unionPath = '${dir.path}/load_phase.dart';
  final entityPath = '${dir.path}/probe_doc.dart';
  File(unionPath).writeAsStringSync(_unionSource);
  File(entityPath).writeAsStringSync(_entitySource);

  final collection = AnalysisContextCollection(includedPaths: [dir.path]);
  final union =
      await collection
              .contextFor(unionPath)
              .currentSession
              .getResolvedLibrary(unionPath)
          as ResolvedLibraryResult;
  final entity =
      await collection
              .contextFor(entityPath)
              .currentSession
              .getResolvedLibrary(entityPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibraries([
    union.element,
    entity.element,
  ]);
  final unionPart = _composeLocal(ir, union.element.uri.toString());
  final entityPart = _composeLocal(ir, entity.element.uri.toString());
  await collection.dispose();

  File('${dir.path}/load_phase.zorphy.dart')
      .writeAsStringSync("part of 'load_phase.dart';\n\n$unionPart");
  File('${dir.path}/probe_doc.zorphy.dart')
      .writeAsStringSync("part of 'probe_doc.dart';\n\n$entityPart");
  File('${dir.path}/program.dart').writeAsStringSync('''
import 'probe_doc.dart';

void main() {
  final doc = ProbeDocMockData.single(seed: 1);
  print('id=\${doc.id}');
  print('email=\${doc.email}');
  print('phase=\${doc.loadPhase.runtimeType}');
  final many = ProbeDocMockData.list(count: 3);
  print('list=\${many.map((e) => e.loadPhase.runtimeType).join(',')}');
}
''');
  return dir;
}

void main() {
  test('a union root from another library seeds the entity field', () async {
    final dir = await _composeFixture();
    final result = Process.runSync(Platform.resolvedExecutable, [
      'run',
      '${dir.path}/program.dart',
    ], workingDirectory: 'example');
    final output = '${result.stdout}\n${result.stderr}';
    expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
    expect(
      output,
      isNot(contains('has no seedable value')),
      reason: 'the reported symptom: an imported union root is unseedable',
    );
    expect(output, contains('phase=LoadPhase'));
    // The @ZorphyMock hint still wins over the type-derived seed.
    expect(output, contains('email=email@example.com'));
    expect(
      output,
      anyOf(contains('list=LoadPhaseLoading'), contains('list=LoadPhaseReady')),
    );
  });
}
