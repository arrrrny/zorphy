// Cross-validator parity for issue #1453:
//  - the Layer 0 validator (validator.dart) and the generation-time resolver
//    must agree on which @ZorphyIntent field types are non-canonical (E004),
//    over the text-judgeable type matrix;
//  - the CLI ProjectValidator and the Layer 0 validator must agree on the
//    part-directive check (both require the directive, even with a stale
//    generated file present).
//
// The resolver is the generator (truth); the Layer 0 validator is AST-only, so
// the matrix covers every type the AST validator can judge — the analyzer-only
// distinctions (enum-vs-class, ZorphyPatch-over-standalone-entity, imported
// DTOs) are resolver-authoritative and are covered by the resolver's own tests.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/validator.dart';
import 'package:zorphy/zorphy_cli.dart';

/// Resolves [source] as one analyzer library and returns its IR.
Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.issue_1453_parity_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/nodes.dart').writeAsStringSync(source);
  final path = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

const _matrix = <String, String>{
  'id': 'String',
  'at': 'DateTime', // canonical in both after the #1453 reconciliation
  'every': 'Duration', // canonical in both after #1435
  'link': 'Uri', // canonical in both after #1435
  'dyn': 'dynamic', // non-canonical in both
  'm': 'Map<String, Object?>', // canonical in both
  'mo': 'Map<Object, Object?>', // canonical in both after the fix
  'l': 'List<String>', // canonical in both
  'nested': 'List<Map<String, Object?>>', // nested: non-canonical in both
  'mapList':
      'Map<String, List<int>>', // Map with a collection value: both reject
  'set': 'Set<String>', // non-canonical in both
  'nestedList': 'List<List<String>>', // nested: non-canonical in both
  'obj': 'Object?', // non-canonical at the top level in both
};

String _intentSource() {
  final fields = _matrix.entries
      .map((e) => '  ${e.value} get ${e.key};')
      .join('\n');
  return "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
      "part 'nodes.zorphy.dart';\n"
      '@ZorphyIntent(replaySafe: true)\n'
      'abstract class \$Nodes {\n'
      '$fields\n'
      '}\n';
}

/// The set of field names the resolver flags with E004.
Set<String> _resolverFlagged(PolymorphicIr ir) {
  final messages = ir.diagnostics
      .where((d) => d.code == ZorphyDiagnosticCode.e004FieldNotEncodable)
      .map((d) => d.message)
      .toList();
  return {
    for (final e in _matrix.entries)
      if (messages.any((m) => m.contains('"${e.key}"'))) e.key,
  };
}

/// The set of field names the Layer 0 validator flags with E004.
Set<String> _layer0Flagged(String source) {
  final diagnostics = const ZorphyArchetypeValidator().validateSource(
    source,
    filePath: 'lib/nodes.dart',
  );
  final messages = diagnostics
      .where((d) => d.codeName == 'ZORPHY_E004')
      .map((d) => d.message)
      .toList();
  return {
    for (final e in _matrix.entries)
      if (messages.any((m) => m.contains('"${e.key}"'))) e.key,
  };
}

void main() {
  test('Layer 0 validator and the generator agree on E004 for every type in '
      'the matrix (issue #1453)', () async {
    final source = _intentSource();
    final ir = await _resolve(source);
    final resolverFlagged = _resolverFlagged(ir);
    final layer0Flagged = _layer0Flagged(source);
    expect(
      layer0Flagged,
      resolverFlagged,
      reason:
          'Layer 0 flagged: ${layer0Flagged.join(', ')}; '
          'generator flagged: ${resolverFlagged.join(', ')}',
    );
  });

  test('specific parity spot-checks: DateTime/Duration/Uri accepted by both, '
      'dynamic and nested rejected by both (issue #1453)', () async {
    final source = _intentSource();
    final ir = await _resolve(source);
    final resolverFlagged = _resolverFlagged(ir);
    final layer0Flagged = _layer0Flagged(source);

    // DateTime is canonical in both (the validator used to reject it);
    // Duration/Uri are canonical in both after #1435.
    for (final f in ['at', 'every', 'link']) {
      expect(
        resolverFlagged,
        isNot(contains(f)),
        reason: 'resolver should accept $f',
      );
      expect(
        layer0Flagged,
        isNot(contains(f)),
        reason: 'Layer 0 should accept $f',
      );
    }
    // dynamic / nested / Set / top-level Object? are rejected by both.
    for (final f in ['dyn', 'nested', 'mapList', 'set', 'nestedList', 'obj']) {
      expect(resolverFlagged, contains(f), reason: 'resolver should flag $f');
      expect(layer0Flagged, contains(f), reason: 'Layer 0 should flag $f');
    }
    // The single-level canonical forms are accepted by both.
    for (final f in ['id', 'm', 'mo', 'l', 'at', 'every', 'link']) {
      expect(
        resolverFlagged,
        isNot(contains(f)),
        reason: 'resolver should accept $f',
      );
      expect(
        layer0Flagged,
        isNot(contains(f)),
        reason: 'Layer 0 should accept $f',
      );
    }
  });

  test('CLI ProjectValidator and the Layer 0 validator agree on the '
      'part-directive check (issue #1453)', () {
    final temp = Directory.systemTemp.createTempSync('zorphy_parity_part_');
    addTearDown(() => temp.deleteSync(recursive: true));
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: parity_probe
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.11.0
  zorphy_annotation: ^3.11.0
dev_dependencies:
  build_runner: ^2.0.0
''');
    Directory('${temp.path}/lib').createSync();
    // An archetype with NO part directive and NO generated file: both must
    // report the missing directive (the CLI bug was a silent pass only when a
    // stale file existed; with no file it already errored — Layer 0 must agree).
    File('${temp.path}/lib/entity.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Entity {
  String get id;
}
''');

    final cli = ProjectValidator(projectDir: temp.path)
        .validate()
        .findings
        .any((f) => f.message.contains('Missing part directive'));
    expect(cli, isTrue, reason: 'CLI must report the missing part directive');

    final layer0 = const ZorphyArchetypeValidator()
        .validateSource(
          File('${temp.path}/lib/entity.dart').readAsStringSync(),
          filePath: 'lib/entity.dart',
        )
        .any((d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE');
    expect(
      layer0,
      isTrue,
      reason: 'Layer 0 must report the missing part directive',
    );
  });
}
