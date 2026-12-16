// Regression for the review of arrrrny/zorphy#828: the nested-contract seed
// #821 added had no base case and no fallback, so two shapes that used to work
// broke.
//
// 1. A CYCLIC `$`-contract graph — a shape `HierarchyResolver` explicitly
//    supports (it keeps a `visited` set "so a self-referential value type
//    terminates") — recursed until `Unhandled exception: Stack Overflow`,
//    where `origin/master` returned normally by omitting the nullable field.
// 2. A nested node that cannot seed ITSELF (a required `Uri`) made the CARRIER
//    throw, where `origin/master` omitted the nullable field / used the empty
//    collection and returned.
//
// Both are pinned here the way the defect is actually visible: composed through
// the real pipeline (analyzer → HierarchyResolver → ArchetypeComposer) and RUN.
// A `contains(...)` assertion on the fragment passes either way, and a stack
// overflow inside a test helper is the worst possible diagnosis surface — it
// kills `list()`, `validMap()` and `corruptMaps()` with it.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

/// A node that references ITSELF through a nullable field.
const _selfReferential = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyEntity(principalKey: #id, schemaVersion: 1)
abstract class $Node {
  String get id;
  $Node? get parent;
}
''';

/// The mutual pair: `$A` reaches `$B`, which reaches `$A` again.
const _mutual = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyValue()
abstract class $A {
  String get id;
  $B? get b;
}

@ZorphyValue()
abstract class $B {
  String get id;
  $A? get a;
}
''';

/// A carrier whose nested node cannot seed itself: `$Child2` has a REQUIRED
/// `Uri`, which is outside the seeder's surface.
const _unseedableChild = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyValue()
abstract class $Child2 {
  // A type the seeder has no honest literal for. This was `Uri`, until the
  // wire-capability closure (#1115) gave Uri a JSON-safe form and a seed.
  BigInt get ref;
}

@ZorphyEntity(principalKey: #id, schemaVersion: 1)
abstract class $Parent2 {
  String get id;
  $Child2? get child;
  List<$Child2> get children;
}
''';

/// Composes [source] through the real generator pipeline.
Future<String> _compose(String source) async {
  final root = Directory('test/.issue_821_cyclic_tmp').absolute.path;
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

/// Runs [composed] together with [program] inside `example/` (so `package:`
/// URIs resolve) and returns its combined stdout+stderr.
String _run(String composed, String program) {
  final directory = Directory('example/.dart_tool')
      .createTempSync('issue_821_cyclic_program_')
      .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'dart:convert';

import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

$program
''');
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    file.path,
  ], workingDirectory: 'example');
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  return output;
}

/// The `parentDepth=<n>` a self-referential walk measured, so the bound is
/// asserted as a NUMBER rather than as "it did not crash".
int _depth(String output) {
  final match = RegExp(r'parentDepth=(\d+)').firstMatch(output);
  expect(
    match,
    isNotNull,
    reason: 'the program prints its walk depth:\n$output',
  );
  return int.parse(match!.group(1)!);
}

void main() {
  test(r'a self-referential `$` contract seeds a bounded chain', () async {
    final output = _run(await _compose(_selfReferential), '''
void main() {
  final node = NodeMockData.single(seed: 1);
  print('id=\${node.id}');
  var depth = 0;
  var cursor = node.parent;
  while (cursor != null) {
    depth++;
    cursor = cursor.parent;
  }
  print('parentDepth=\$depth');
  final many = NodeMockData.list(count: 3);
  print('list=\${many.map((e) => e.id).join(',')}');
  final wire = NodeWireFixtures.validMap(seed: 1);
  print('wire=\${jsonEncode(wire['id'])}');
  print('corruptMaps=\${NodeWireFixtures.corruptMaps().length}');
}
''');

    // The regression: this program used to die `Unhandled exception: Stack
    // Overflow` (exit 255) before printing anything.
    expect(output, contains('id=id-1'));
    expect(
      output,
      isNot(contains('Stack Overflow')),
      reason: 'the nested seed must bottom out instead of overflowing',
    );

    // Bounded, and bounded by a real recursion rather than a truncation to
    // null: the nullable field still seeds one level deep at least.
    final depth = _depth(output);
    expect(
      depth,
      greaterThan(0),
      reason: 'a nullable nested field still seeds',
    );
    expect(
      depth,
      lessThanOrEqualTo(8),
      reason: 'a cyclic graph terminates at the nesting cap',
    );

    // `list()` and `validMap()` inherit `single()`, so they inherit neither a
    // stack overflow nor a throw.
    expect(output, contains('list=id-0,id-1,id-2'));
    expect(output, contains('wire="id-1"'));
    expect(output, contains('corruptMaps='));
  });

  test(
    r'a mutually recursive `$` contract pair seeds a bounded chain',
    () async {
      final output = _run(await _compose(_mutual), '''
void main() {
  final a = AMockData.single(seed: 1);
  print('id=\${a.id}');
  var depth = 0;
  var cursor = a.b;
  while (cursor != null) {
    depth++;
    cursor = cursor.a?.b;
  }
  print('parentDepth=\$depth');
  print('list=\${AMockData.list(count: 2).length}');
}
''');

      expect(output, contains('id=id-1'));
      expect(
        output,
        isNot(contains('Stack Overflow')),
        reason:
            'the mutual pair must bottom out too, not just a self-reference',
      );
      final depth = _depth(output);
      expect(depth, greaterThan(0));
      expect(depth, lessThanOrEqualTo(8));
      expect(output, contains('list=2'));
    },
  );

  test(
    'a nested node that cannot seed itself leaves the carrier seeded',
    () async {
      final output = _run(await _compose(_unseedableChild), r'''
void main() {
  final parent = Parent2MockData.single(seed: 1);
  print('id=${parent.id}');
  print('child=${parent.child}');
  print('children=${parent.children.length}');
  print('list=${Parent2MockData.list(count: 2).length}');
  print('validMap=${Parent2WireFixtures.validMap(seed: 1)['id']}');
}
''');

      // The nested node's REFUSAL must not escape: `child` stays null and the
      // collection stays EMPTY, which is exactly what the pre-#821 emitter
      // answered. Only a REQUIRED carrier may propagate it.
      expect(output, contains('id=id-1'));
      expect(output, contains('child=null'));
      expect(output, contains('children=0'));
      expect(output, contains('list=2'));
      expect(output, contains('validMap=id-1'));
      expect(
        output,
        isNot(contains('has no seedable value')),
        reason:
            'an unseedable nested node degrades to the omission, not a throw',
      );
    },
  );
}
