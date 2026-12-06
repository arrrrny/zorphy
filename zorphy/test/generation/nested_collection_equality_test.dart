// Runtime proof that generated value equality is DEEP: a collection field
// compares and hashes by content at every level, and keeps doing so after the
// wire codec rebuilds its nested collections.
//
// The emitters route collection fields through `ZorphyCollections.equals` /
// `.hash` (#285, #294), whose contract is content equality because a
// snapshotted collection — and every collection a wire codec rebuilds — is a
// fresh instance on every value. That entry point forwarded to the SHALLOW
// patch-diff helper, whose map/list branches compare a nested value with `!=`
// (identity). So a record with a `Map<String, Object?>` payload printed
// identically and compared unequal immediately after a JSON hop, and
// `value == value.copyWith()` could fail for a nested structure. This is how
// zuraffa_codegen#145's idempotency round trip failed.
//
// The harness is the production one (#189/#232 style): annotated fixture
// sources are resolved by the analyzer and composed by `ArchetypeComposer`, so
// the classes, codecs and equality the test executes are exactly what
// build_runner would splice into a library's shared part.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _tmpRoot = Directory('test/.nested_collection_equality_tmp');

/// Resolves [sources] the way the generator sees a library.
Future<PolymorphicIr> _resolve(Map<String, String> sources) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/receipt.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// Composes [ir] through the production composer, writes the fragment next to
/// [sources], runs [body] inside `main()` and returns the composed SOURCE plus
/// the program's stdout.
Future<({String emitted, String out})> _runComposed(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body,
) async {
  final emitted = const ArchetypeComposer().compose(ir);

  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('run_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final program =
      '''
$_annotationImport
import 'dart:convert';
import 'dart:io';

$emitted

void main() {
  stdout.writeln('==BEGIN==');
$body
  stdout.writeln('==END==');
}
''';
  File('${fixture.path}/main.dart').writeAsStringSync(program);

  final result = await Process.run(Platform.resolvedExecutable, [
    'run',
    '${fixture.path}/main.dart',
  ], workingDirectory: fixture.path);
  if (result.exitCode != 0) {
    fail(
      'composed program failed (exit ${result.exitCode})\n'
      '--- stdout ---\n${result.stdout}\n'
      '--- stderr ---\n${result.stderr}\n'
      '--- composed ---\n$emitted',
    );
  }
  final out = result.stdout as String;
  final begin = out.indexOf('==BEGIN==');
  final end = out.indexOf('==END==');
  if (begin < 0 || end < 0) {
    fail('composed program produced no marker block\n$out\n$emitted');
  }
  return (
    emitted: emitted,
    out: out.substring(begin + '==BEGIN=='.length, end).trim(),
  );
}

/// The reported shape: an entity whose payload is a map of `Object?` (so it
/// carries NESTED maps) and a list of maps. Both are exactly what a JSON hop
/// rebuilds into fresh instances.
const _fixture =
    '''
$_annotationImport

@ZorphyEntity(principalKey: #id)
abstract class \$Receipt {
  String get id;
  Map<String, Object?> get payload;
  List<Map<String, Object?>> get rows;
}
''';

Map<String, String> _lines(String out) => {
  for (final line in out.split('\n'))
    if (line.contains('='))
      line.substring(0, line.indexOf('=')): line.substring(
        line.indexOf('=') + 1,
      ),
};

void main() {
  late PolymorphicIr ir;

  setUpAll(() async {
    ir = await _resolve({'receipt.dart': _fixture});
    expect(
      ir.diagnostics.map((d) => d.codeName),
      isEmpty,
      reason: 'the nested-collection fixture must resolve clean',
    );
  });

  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('equality and hashing are deep, and survive the wire round trip', () async {
    final result = await _runComposed(
      ir,
      {'receipt.dart': _fixture},
      '''
  Receipt build() => Receipt.fromTrusted(
    id: 'r1',
    payload: <String, Object?>{
      'ok': true,
      'value': <String, Object?>{'receipt': 'r1'},
    },
    rows: <Map<String, Object?>>[
      <String, Object?>{'sku': 'a', 'qty': 1},
      <String, Object?>{'sku': 'b', 'qty': 2},
    ],
  );

  final a = build();
  final b = build();

  // Distinct instances at every level, identical contents.
  stdout.writeln('payloadDistinct=' + (!identical(a.payload, b.payload)).toString());
  stdout.writeln('equal=' + (a == b).toString());
  stdout.writeln('hashEqual=' + (a.hashCode == b.hashCode).toString());

  // A snapshot copy rebuilds the outer map, so equality must not depend on the
  // instance.
  final copy = a.copyWith();
  stdout.writeln('copyMapRebuilt=' + (!identical(copy.payload, a.payload)).toString());
  stdout.writeln('copyEqual=' + (a == copy).toString());
  stdout.writeln('copyHashEqual=' + (a.hashCode == copy.hashCode).toString());

  // THE REGRESSION: a wire hop rebuilds every nested collection. Before the
  // deep-equality fix the value printed identically and compared unequal.
  final restored = Receipt.fromWire(
    jsonDecode(jsonEncode(a.toWire())) as Map<String, Object?>,
  );
  stdout.writeln('wireOk=' + restored.isOk.toString());
  if (restored.isOk) {
    final back = restored.valueOrNull!;
    stdout.writeln('wirePayloadDistinct=' +
        (!identical(back.payload, a.payload)).toString());
    stdout.writeln('wireEqual=' + (back == a).toString());
    stdout.writeln('wireHashEqual=' + (back.hashCode == a.hashCode).toString());
    stdout.writeln('wireNested=' + back.payload['value'].toString());
  }

  // A difference buried in a nested value must still be detected.
  final changedValue = a.copyWith(
    payload: <String, Object?>{
      'ok': true,
      'value': <String, Object?>{'receipt': 'r2'},
    },
  );
  stdout.writeln('changedValueDiffers=' + (a != changedValue).toString());
  stdout.writeln('changedValueRehashes=' +
      (a.hashCode != changedValue.hashCode).toString());

  // A difference one level down inside the list of maps must be detected too.
  final changedRow = a.copyWith(
    rows: <Map<String, Object?>>[
      <String, Object?>{'sku': 'a', 'qty': 1},
      <String, Object?>{'sku': 'b', 'qty': 9},
    ],
  );
  stdout.writeln('changedRowDiffers=' + (a != changedRow).toString());
  stdout.writeln('changedRowRehashes=' +
      (a.hashCode != changedRow.hashCode).toString());
''',
    );

    final lines = _lines(result.out);

    // The generated `==`/`hashCode` must route through the deep helper: this is
    // the wiring the runtime assertions below depend on, and it fails closed if
    // an emitter ever switches a collection field back to plain `==`.
    expect(
      result.emitted,
      contains('ZorphyCollections.equals(this.payload, other.payload)'),
    );
    expect(result.emitted, contains('ZorphyCollections.hash(payload)'));
    expect(
      result.emitted,
      contains('ZorphyCollections.equals(this.rows, other.rows)'),
    );
    expect(result.emitted, contains('ZorphyCollections.hash(rows)'));

    expect(lines['payloadDistinct'], 'true');
    expect(
      lines['equal'],
      'true',
      reason: 'equal nested payloads must compare equal',
    );
    expect(lines['hashEqual'], 'true');
    expect(lines['copyMapRebuilt'], 'true');
    expect(
      lines['copyEqual'],
      'true',
      reason: 'an unchanged copy must be equal',
    );
    expect(lines['copyHashEqual'], 'true');

    expect(lines['wireOk'], 'true');
    expect(
      lines['wirePayloadDistinct'],
      'true',
      reason: 'the wire hop must rebuild the map',
    );
    expect(
      lines['wireEqual'],
      'true',
      reason: 'a value must survive its own wire round trip',
    );
    expect(lines['wireHashEqual'], 'true');
    expect(lines['wireNested'], '{receipt: r1}');

    expect(lines['changedValueDiffers'], 'true');
    expect(lines['changedValueRehashes'], 'true');
    expect(lines['changedRowDiffers'], 'true');
    expect(lines['changedRowRehashes'], 'true');
  });
}
