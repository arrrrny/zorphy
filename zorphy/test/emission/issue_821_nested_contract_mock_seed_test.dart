// Regression for arrrrny/zorphy#821: `<Name>MockData` / `<Name>WireFixtures`
// could not seed a field typed as another `$`-declared contract.
//
// The mock seeder's per-field classifier had no branch for a nested archetype:
// it answered `null` for `$SellerKey`, so the payload's required `sellerKey`
// parameter made the whole builder throw
//
//   Unsupported operation: ProbeDocMockData has no seedable value:
//     sellerKey is $SellerKey, which this emitter cannot seed
//
// even though the leaf's OWN seeder (`SellerKeyMockData.single(seed: 7)`) works
// — the emitter already emits one MockData class per node. The nested field is
// therefore seedable by RECURSION: `<Clean>MockData.single(seed: <seed>)`, a
// pure function of the caller's seed like every other kind.
//
// This test composes the issue's verbatim snippet through the real pipeline
// (analyzer → HierarchyResolver → ArchetypeComposer), then RUNS the composed
// library, because the defect is only visible in the emitted source: the
// emitter happily produced `throw UnsupportedError(...)` and every
// `contains(...)` assertion on the fragment passed.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

/// The issue's minimal reproducer, verbatim.
const _source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyValue()
abstract class $SellerKey {
  String get channelId;
  String get sellerId;
}

@ZorphyEntity(principalKey: #documentId, schemaVersion: 1)
abstract class $ProbeDoc {
  String get documentId;
  $SellerKey get sellerKey;
}
''';

/// Composes [source] through the real generator pipeline.
Future<String> _compose(String source) async {
  final root = Directory('test/.issue_821_tmp').absolute.path;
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
      .createTempSync('issue_821_program_')
      .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'dart:convert';

import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

void main() {
  final doc = ProbeDocMockData.single(seed: 1);
  print('documentId=\${doc.documentId}');
  print('channelId=\${doc.sellerKey.channelId}');
  print('sellerId=\${doc.sellerKey.sellerId}');
  final again = ProbeDocMockData.single(seed: 1);
  print('stable=\${again.sellerKey.channelId == doc.sellerKey.channelId}');
  final many = ProbeDocMockData.list(count: 3);
  print(
    'list=\${many.map((e) => e.sellerKey.channelId).join(',')}',
  );
  print('validMap=\${jsonEncode(ProbeDocWireFixtures.validMap(seed: 1))}');
  print('corruptMaps=\${ProbeDocWireFixtures.corruptMaps().length}');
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
  test(r'a nested `$`-contract field seeds through its own MockData', () async {
    final output = _run(await _compose(_source));

    expect(
      output,
      isNot(contains('has no seedable value')),
      reason: 'the reported symptom: a nested contract field is unseedable',
    );
    // The leaf's own seeder emits `<field>-<seed>` String seeds, so the value
    // proves the aggregate recursed into `SellerKeyMockData.single(seed: 1)`
    // with the CALLER's seed rather than fabricating a leaf of its own.
    expect(output, contains('documentId=documentid-1'));
    expect(output, contains('channelId=channelid-1'));
    expect(output, contains('sellerId=sellerid-1'));

    // `single(seed:)` stays a pure function of the seed.
    expect(output, contains('stable=true'));

    // `list(count:)` seeds element `i` with `i`, so the nested value follows.
    expect(output, contains('list=channelid-0,channelid-1,channelid-2'));

    // `<Name>WireFixtures` is built on `single(seed:)`, so it inherits the
    // recursion: `validMap()` carries the nested contract as a nested map.
    expect(output, contains('"sellerKey"'));
    expect(output, contains('channelid-1'));
    // Pinned, not a bare prefix match: the program PRINTS
    // `corruptMaps=${…length}`, so `contains('corruptMaps=')` was satisfied the
    // moment the program ran at all (review of #828). 3 = one missing-key map
    // per required field (`documentId`, `sellerKey`) plus the wrong-type map for
    // the scalar one, so a nested-carrying node that stopped corrupting now
    // fails here instead of passing.
    expect(output, contains('corruptMaps=3'));
  });
}
