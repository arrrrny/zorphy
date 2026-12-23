// Regression for arrrrny/zorphy#1272: an `@ZorphyIntent` could not carry an
// IMPORTED `@ZorphyValue`/`@ZorphyUnion` field.
//
// `_intentEncodability` refused every `@ZorphyValue` declared outside the
// intent's own library, on the assumption that the composer's `knownNodes`
// was the only way the boundary codec could classify a nested node. The
// generated value carries its own `toWire`/`fromWire` wherever it is
// declared, so the intent only needs the field classified as a nested node:
// the wire metadata records the imported contract (recovered from the SPEC
// while a sibling library's part is unreadable, #1257).
//
// The fixture resolves two real libraries in one analyzer context, composes
// each library's part the way `_ZorphySharedPartBuilder` does (local roots
// only), writes both parts and RUNS the program: the defect only shows on the
// wire, where a scalar-classified value encodes as a raw object and cannot
// decode back.

@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Library A: the contract values, a nullable-friendly nested value and a
/// union whose variants are plain value classes.
const _contractSource =
    '''
$_annotationImport
part 'contract.zorphy.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$SellerKey {
  String get id;
}

@ZorphyValue(discriminator: 'kind')
abstract class \$CommandData {
  String get note;
  \$SellerKey get seller;
  \$SellerKey? get maybeSeller;
}

@ZorphyUnion()
abstract class \$Outcome {
  factory \$Outcome.ok(String note) = \$OutcomeOk;
  factory \$Outcome.bad() = \$OutcomeBad;
}

class \$OutcomeOk implements \$Outcome {
  final String note;
  const \$OutcomeOk(this.note);
}

class \$OutcomeBad implements \$Outcome {
  const \$OutcomeBad();
}
''';

/// Library B: the intent, carrying library A's values directly, nullably and
/// inside the two supported collections, plus the union.
const _intentSource =
    '''
$_annotationImport
import 'contract.dart';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ScrapePageIntent {
  CommandData get target;
  CommandData? get maybeTarget;
  List<CommandData> get targets;
  Map<String, CommandData> get targetsByName;
  Outcome get outcome;
}
''';

/// The same intent written against a FOREIGN package's contract.
const _foreignIntentSource =
    '''
$_annotationImport
import 'package:contract_pkg/contract.dart';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ScrapePageIntent {
  CommandData get target;
  CommandData? get maybeTarget;
  List<CommandData> get targets;
  Map<String, CommandData> get targetsByName;
  Outcome get outcome;
}
''';

/// The foreign intent written against a PREFIX-ONLY import: the generated
/// part must spell every payload `p.CommandData` / `p.Outcome`, because the
/// unprefixed names are not in the intent library's scope (#1287 review).
const _foreignPrefixedIntentSource =
    '''
$_annotationImport
import 'package:contract_pkg/contract.dart' as p;

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ScrapePageIntent {
  p.CommandData get target;
  p.CommandData? get maybeTarget;
  List<p.CommandData> get targets;
  Map<String, p.CommandData> get targetsByName;
  p.Outcome get outcome;
}
''';

/// The round-trip program: every imported payload shape constructed, encoded,
/// decoded back in STRICT mode and digested twice.
const _roundTripBody = r'''
  final target = CommandData.fromTrusted(
    note: 'n-1',
    seller: SellerKey.fromTrusted(id: 's-1'),
    maybeSeller: SellerKey.fromTrusted(id: 's-2'),
  );
  final intent = ScrapePageIntent(
    target: target,
    maybeTarget: CommandData.fromTrusted(
      note: 'n-2',
      seller: SellerKey.fromTrusted(id: 's-3'),
      maybeSeller: null,
    ),
    targets: [target],
    targetsByName: {'primary': target},
    outcome: Outcome.ok('fine'),
  );

  final wire = intent.toWire();
  stdout.writeln('targetWire=' + wire['target'].toString());
  final back = ScrapePageIntent.fromWire(wire, mode: ZorphyWireMode.strict);
  stdout.writeln('strictOk=' + (back is BoundaryOk).toString());
  if (back is BoundaryOk<ScrapePageIntent>) {
    stdout.writeln('targetSeller=' + back.value.target.seller.id);
    stdout.writeln('maybeSeller=' + (back.value.target.maybeSeller?.id ?? 'null'));
    stdout.writeln('nullableTarget=' + (back.value.maybeTarget?.note ?? 'null'));
    stdout.writeln('listLength=' + back.value.targets.length.toString());
    stdout.writeln('mapKey=' + back.value.targetsByName.keys.single);
    stdout.writeln('outcome=' + back.value.outcome.toString());
    stdout.writeln(
        'digestSame=' +
            (back.value.intentDigest() == intent.intentDigest()).toString());
  }
  stdout.writeln('digestStable=' +
      (intent.intentDigest() == intent.intentDigest()).toString());
''';

void _expectRoundTrip(Map<String, String> lines) {
  expect(lines['strictOk'], 'true', reason: 'strict wire round-trips');
  expect(lines['targetSeller'], 's-1');
  expect(lines['maybeSeller'], 's-2');
  expect(lines['nullableTarget'], 'n-2');
  expect(lines['listLength'], '1');
  expect(lines['mapKey'], 'primary');
  expect(lines['outcome'], contains('OutcomeOk'));
  expect(lines['digestSame'], 'true', reason: 'digest survives the wire');
  expect(
    lines['digestStable'],
    'true',
    reason: 'intentDigest() is deterministic',
  );
}

/// Builds a fixture where the contract lives in its OWN package
/// (`contract_pkg`) and the intent imports it through
/// `package:contract_pkg/contract.dart`.
///
/// The contract package is a real package (its own `package_config` entry) and
/// its generated part is written FIRST, so the intent library resolves the
/// foreign contract: the `wireElementTypes` path, not the same-package spec
/// recovery.
Future<Directory> _composeForeignFixture({
  String intentSource = _foreignIntentSource,
}) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('foreign_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final contractDir = Directory('${dir.path}/contract_pkg/lib')
    ..createSync(recursive: true);
  File('${contractDir.path}/contract.dart').writeAsStringSync(_contractSource);
  File('${dir.path}/contract_pkg/pubspec.yaml').writeAsStringSync(
    'name: contract_pkg\n'
    'environment:\n'
    '  sdk: ">=3.13.0 <4.0.0"\n',
  );

  // zorphy's own package config plus the fixture-local `contract_pkg`. The
  // copied entries are made absolute first: they are written relative to the
  // original `.dart_tool`, and this file lives in a temp directory.
  final configFile = File('.dart_tool/package_config.json');
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  final base = configFile.absolute.parent.uri;
  final packages = <Map<String, Object?>>[
    for (final package
        in (config['packages'] as List).cast<Map<String, Object?>>())
      {
        ...package,
        'rootUri': base.resolve(package['rootUri']! as String).toString(),
      },
    {
      'name': 'contract_pkg',
      'rootUri': Uri.directory('${dir.path}/contract_pkg').toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.8',
    },
  ];
  Directory('${dir.path}/.dart_tool').createSync(recursive: true);
  File('${dir.path}/.dart_tool/package_config.json')
      .writeAsStringSync(jsonEncode({...config, 'packages': packages}));

  // 1. Generate the contract package's part first, so it is readable.
  await _composeLibraryInto(
    libraryPath: '${contractDir.path}/contract.dart',
    partPath: '${contractDir.path}/contract.zorphy.dart',
    includePath: contractDir.path,
  );

  // 2. The intent library resolves the now-readable foreign contract.
  final appDir = Directory('${dir.path}/app')..createSync(recursive: true);
  File('${appDir.path}/intents.dart').writeAsStringSync(intentSource);
  await _composeLibraryInto(
    libraryPath: '${appDir.path}/intents.dart',
    partPath: '${appDir.path}/intents.zorphy.dart',
    includePath: dir.path,
  );
  return appDir;
}

/// Resolves ONE library, composes its local part and writes it with its
/// `part of` header.
Future<void> _composeLibraryInto({
  required String libraryPath,
  required String partPath,
  required String includePath,
}) async {
  final collection = AnalysisContextCollection(includedPaths: [includePath]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  expect(
    ir.diagnostics.map((d) => d.codeName),
    isEmpty,
    reason: 'the imported-payload fixture must resolve clean',
  );
  final part = _composeLocal(ir, resolved.element.uri.toString());
  final libraryName = libraryPath.split('/').last.replaceAll('.dart', '');
  File(partPath).writeAsStringSync("part of '$libraryName.dart';\n\n$part");
  await collection.dispose();
}

final _tmpRoot = Directory('test/.issue_1272_tmp');

/// Resolves [sources] as one graph, composes each library's own part (the
/// shared-part model: local roots, top-level surfaces scoped to local nodes)
/// and writes every part beside its library. Returns the fixture directory.
Future<Directory> _composeFixture(Map<String, String> sources) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${dir.path}/${entry.key}').writeAsStringSync(entry.value);
  }

  final collection = AnalysisContextCollection(includedPaths: [dir.path]);
  final elements = <LibraryElement>[];
  for (final name in sources.keys) {
    final path = '${dir.path}/$name';
    final resolved =
        await collection
                .contextFor(path)
                .currentSession
                .getResolvedLibrary(path)
            as ResolvedLibraryResult;
    elements.add(resolved.element);
  }
  final ir = HierarchyResolver.resolveLibraries(elements);
  expect(
    ir.diagnostics.map((d) => d.codeName),
    isEmpty,
    reason: 'the imported-payload fixture must resolve clean',
  );
  for (final element in elements) {
    final part = _composeLocal(ir, element.uri.toString());
    final libraryName = element.uri.pathSegments.last.replaceAll('.dart', '');
    File('${dir.path}/$libraryName.zorphy.dart')
        .writeAsStringSync("part of '$libraryName.dart';\n\n$part");
  }
  await collection.dispose();
  return dir;
}

/// The composed part body for ONE library of the shared graph, mirroring
/// `_ZorphySharedPartBuilder.build`.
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

/// Writes [body] as `main.dart` in [dir] and runs it, returning stdout lines
/// keyed by the `name=value` prefix each line carries.
Map<String, String> _run(
  Directory dir,
  String body, {
  String imports = '''
import 'contract.dart';
import 'intents.dart';
''',
}) {
  File('${dir.path}/main.dart').writeAsStringSync('''
import 'dart:convert';
import 'dart:io';

import 'package:zorphy_annotation/zorphy_annotation.dart';

$imports
void main() {
  stdout.writeln('==BEGIN==');
$body
  stdout.writeln('==END==');
}
''');
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    'main.dart',
  ], workingDirectory: dir.path);
  final output = '${result.stdout}\n${result.stderr}';
  if (result.exitCode != 0) {
    fail('composed program failed (exit ${result.exitCode}):\n$output');
  }
  final lines = <String, String>{};
  for (final line in output.split('\n')) {
    final index = line.indexOf('=');
    if (index > 0) lines[line.substring(0, index)] = line.substring(index + 1);
  }
  return lines;
}

void main() {
  group('#1272 — imported @ZorphyValue/@ZorphyUnion intent fields', () {
    test(
      'cross-library values round-trip strict and digest deterministically',
      () async {
        final dir = await _composeFixture({
          'contract.dart': _contractSource,
          'intents.dart': _intentSource,
        });
        final lines = _run(dir, _roundTripBody);
        _expectRoundTrip(lines);
      },
    );

    test('a value from a FOREIGN package round-trips strict', () async {
      final dir = await _composeForeignFixture();
      final lines = _run(
        dir,
        _roundTripBody,
        imports: '''
import 'package:contract_pkg/contract.dart';
import 'intents.dart';
''',
      );
      _expectRoundTrip(lines);
    });

    test('a PREFIX-ONLY foreign import round-trips strict', () async {
      // #1287 review: the intent library imports the contract as `p`, so the
      // generated part can only name `p.CommandData` / `p.Outcome`. The
      // resolver used the analyzer display string (`CommandData`), which the
      // library does not bring into scope unprefixed.
      final dir = await _composeForeignFixture(
        intentSource: _foreignPrefixedIntentSource,
      );
      final lines = _run(
        dir,
        _roundTripBody,
        imports: '''
import 'package:contract_pkg/contract.dart';
import 'intents.dart';
''',
      );
      _expectRoundTrip(lines);
    });

    test(
      'dynamic is rejected by HierarchyResolver like canonical_json',
      () async {
        final ir = await _resolveOnly({
          'intents.dart':
              '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$AnythingIntent {
  dynamic get anything;
  List<dynamic> get many;
  Map<String, dynamic> get byKey;
}
''',
        });
        final codes = ir.diagnostics.map((d) => d.codeName).toList();
        expect(codes, contains('ZORPHY_E004'));
        expect(
          ir
              .rootFor('AnythingIntent')!
              .fields
              .map((f) => f.hasCanonicalCommandForm),
          everyElement(isFalse),
          reason: 'dynamic has no canonical JSON form at any position',
        );
      },
    );
  });
}

/// Resolves [sources] without composing, for diagnostics-only assertions.
Future<PolymorphicIr> _resolveOnly(Map<String, String> sources) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('resolve_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${dir.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final path = '${dir.path}/intents.dart';
  final collection = AnalysisContextCollection(includedPaths: [dir.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}
