import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';

Future<String> _compose(String source) async {
  final root = Directory('test/.issue_1451_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    if (Directory(root).existsSync()) {
      Directory(root).deleteSync(recursive: true);
    }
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

const src5a = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'probe.zorphy.dart';
enum MyEnum { a, b, c }
@ZorphyValue()
abstract class $Grid {
  List<Set<MyEnum?>> get grid;
}
''';
void main() {
  test('diag pins List<Set<MyEnum?>> emission (#1451)', () async {
    final o = await _compose(src5a);
    expect(o, contains('ZorphyPatchWire.enumByName<MyEnum>'));
    expect(
      o,
      contains('grid == null ? _value.grid : grid as List<Set<MyEnum?>>'),
    );
    expect(o, isNot(contains('_boundaryAs<MyEnum')));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
