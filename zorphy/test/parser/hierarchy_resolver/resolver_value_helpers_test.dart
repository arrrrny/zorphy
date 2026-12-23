// Paired test for lib/src/parser/hierarchy_resolver/resolver_value_helpers.dart:
// the recursive payload-field check and the small shape predicates behind the
// intent-encodability verdict.
//
// Pinned through the resolver's public entry point: a `@ZorphyValue` payload is
// a canonical command payload only when its OWN fields are encodable, so a
// nested `Duration` is still refused (issue #606 review, arrrrny/zorphy#1277).

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

Future<PolymorphicIr> _resolveFiles(Map<String, String> files) async {
  final root = Directory('test/.issue_1277_value_helpers_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in files.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final path = '${fixture.path}/probe.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

void main() {
  Iterable<ZorphyDiagnostic> e004(PolymorphicIr ir) => ir.diagnostics.where(
    (diagnostic) =>
        diagnostic.code == ZorphyDiagnosticCode.e004FieldNotEncodable,
  );

  test('whose own field has no wire codec is still refused', () async {
    final ir = await _resolveFiles({
      'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  Duration get ttl;
}

final class ImportedData implements \$ImportedData {
  @override
  final Duration ttl;
  ImportedData({required this.ttl});
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'ttl': ttl.inMicroseconds};
  static ZorphyBoundaryResult<ImportedData> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''',
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  \$ImportedData get target;
}
''',
    });
    expect(
      e004(ir).single.message,
      contains('ImportedData'),
      reason: 'the imported value is still validated field by field',
    );
  });

  test('whose INHERITED field has no wire codec is still refused', () async {
    final ir = await _resolveFiles({
      'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$BaseData {
  Duration get ttl;
}

@ZorphyValue(discriminator: 'kind')
abstract class \$ChildData implements \$BaseData {
  String get note;
}

final class ChildData implements \$ChildData {
  @override
  final Duration ttl;
  @override
  final String note;
  ChildData({required this.ttl, required this.note});
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'ttl': ttl.inMicroseconds, 'note': note};
  static ZorphyBoundaryResult<ChildData> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''',
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  \$ChildData get target;
}
''',
    });
    expect(
      e004(ir).single.message,
      contains('ChildData'),
      reason:
          'the generated payload carries ancestor fields, so an inherited '
          'Duration must refuse exactly like one declared directly',
    );
  });
}
