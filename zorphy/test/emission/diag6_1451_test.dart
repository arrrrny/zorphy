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
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved = await collection.contextFor(path).currentSession.getResolvedLibrary(path) as ResolvedLibraryResult;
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
  test('diag', () async {
    final o = await _compose(src5a);
    final lines = o.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].contains('enumByName<MyEnum>') || lines[i].contains('null ?') || (i>0 && lines[i-1].contains('nestedValue_grid') && lines[i].contains('_boundaryAs<MyEnum'))) {
        print('L${i+1}: ${lines[i].trim()}');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
