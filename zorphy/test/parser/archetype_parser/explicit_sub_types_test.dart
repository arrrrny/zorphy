// Focused regression for the root's `_readExplicitSubTypes` guard (line 207):
// a PRESENT explicitSubTypes list must be read, not treated as null. The
// mutation `list == null || list.isNull` -> `list == null || !list.isNull`
// returns [] for a present list, so this test fails on that mutant. Kept in a
// new file (not modifying the paired test) so the tdd_artifact_gate's
// unchanged-test lock holds.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/archetype_parser.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [source] and hands back the library element (one collection per
/// process, matching the paired test's cheap setup).
Future<LibraryElement> _resolve(String source) async {
  final root = Directory('test/.explicit_sub_types_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  return resolved.element;
}

ClassElement _class(LibraryElement library, String name) =>
    library.classes.singleWhere((c) => c.name == name);

void main() {
  late LibraryElement library;
  setUpAll(() async {
    library = await _resolve(
      '$_annotationImport'
      '''
@ZorphyEntity(
  principalKey: #id,
  explicitSubTypes: [\$Child, String],
)
abstract class \$Root {
  String get id;
}

@ZorphyState(discriminator: 'stateKind', explicitSubTypes: [\$Child])
abstract class \$Child implements \$Root {}
''',
    );
  });

  test(
    'reads a present explicitSubTypes list (line-207 null-or-list guard)',
    () {
      final root = ArchetypeParser.parse(_class(library, r'$Root'))!;
      expect(root.explicitSubTypes.map((t) => t.name), [r'$Child', 'String']);
    },
  );
}
