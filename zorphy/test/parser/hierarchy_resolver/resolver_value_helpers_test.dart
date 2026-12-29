// Paired test for lib/src/parser/hierarchy_resolver/resolver_value_helpers.dart:
// the recursive payload-field check and the small shape predicates behind the
// intent-encodability verdict, plus the source-text recovery
// (`_unresolvedTypeReferences`) the wire-interface codec resolution reads.
//
// Pinned through the resolver's public entry point: a `@ZorphyValue` payload is
// a canonical command payload only when its OWN fields are encodable, so a
// nested `Duration` is still refused (issue #606 review, arrrrny/zorphy#1277).
// A prefix-qualified type is written in source but resolved by element, so the
// qualifier must be matched to the resolved interface, not read as a type.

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

  // The type reference is written `p.CommandData` while the element resolves
  // to `CommandData`: `_unresolvedTypeReferences` must treat `p` as the
  // qualifier of the resolved name, never as a type of its own.
  test('a prefix-only payload keeps its written spelling', () async {
    final ir = await _resolveFiles({
      'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class CommandData {
  static ZorphyBoundaryResult<CommandData> fromWire(
    Map<String, Object?> raw,
  ) => throw UnimplementedError();
  String get note;
}
''',
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart' as p;

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$Cmd {
  p.CommandData get target;
  List<p.CommandData> get targets;
}
''',
    });

    final fields = {
      for (final field in ir.rootFor('Cmd')!.fields) field.name: field,
    };
    expect(fields['target']!.type, 'p.CommandData');
    expect(fields['target']!.wireElementTypes, contains('p.CommandData'));
    expect(fields['targets']!.type, 'List<p.CommandData>');
    expect(fields['targets']!.wireElementTypes, contains('p.CommandData'));
  });

  test(
    'a prefix that reaches the enum through a barrel re-export is kept',
    () async {
      final ir = await _resolveFiles({
        'enums.dart': 'enum Tier { low, unknown }\n',
        'barrel.dart': "export 'enums.dart';\n",
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'barrel.dart' as e;

part 'probe.zorphy.dart';

@ZorphyValue()
class \$Level {
  @ZorphyField(unknownEnumValue: e.Tier.unknown)
  final e.Tier tier;
}
''',
      });

      final field = ir.nodeFor(r'$Level')!.fields.single;
      expect(field.unknownEnumValue, 'e.Tier.unknown');
    },
  );
}
