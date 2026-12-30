// Cross-emitter regression for zorphy#534: a field name containing `$`.
//
// `$` is legal in a Dart identifier, so `$price` / `$$all` reach the emitters
// as ordinary field names. Every emitter that splices a name into a generated
// string literal — `name`/`jsonKey`/`pointer` constants, lens paths, the
// resolver's switch arms and `startsWith` test, the descriptor's `Field(...)`
// name, the patch envelope's `wire[...]` key — used to emit the raw name and
// produce `name: '$$all'`, which does not compile (`Expected an identifier` /
// `Undefined name 'all'`).
//
// This table pins ALL of those paths at once, then proves the composed library
// analyzes clean. The whole-library acceptance (not just a `contains` on one
// emitter's string) is what makes the test see the compile error: an emitter
// that stops escaping fails here even if its own row was updated.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

import '../support/probe_analysis_options.dart';

/// The zorphy package root, located by upward search rather than a relative
/// `Directory.current.parent` lookup. Under `dart test`, `Platform.script` is
/// a compiled kernel dill, not the source file, so the process CWD (the runner
/// sets it to the package root, and no test mutates it any more) is the
/// primary seed; the script parent is a fallback for direct `dart run`. Both
/// walk up to `pubspec.yaml` + `lib/zorphy.dart`.
Directory _packageRoot() {
  final seeds = <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ];
  for (final seed in seeds) {
    var dir = seed;
    while (true) {
      if (File('${dir.path}/pubspec.yaml').existsSync() &&
          File('${dir.path}/lib/zorphy.dart').existsSync()) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  fail('could not locate the zorphy package root');
}

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Composes the generated library for [source] through the real pipeline.
Future<String> _compose(String source) async {
  final root = Directory('test/.dollar_534_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/nodes.dart').writeAsStringSync(source);
  final path = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

/// Writes [out] into a probe package and asserts `dart analyze --fatal-infos`
/// is clean — the generated code must actually COMPILE, which is the half of
/// #534 a `contains` assertion cannot see.
void _expectAnalyzes(String out) {
  final probe = Directory('test/.dollar_534_analyze').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_534\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: ${_packageRoot().parent.uri.resolve('zorphy_annotation/').toFilePath()}\n'
    '  zorphy:\n'
    '    path: ${_packageRoot().uri.resolve('').toFilePath()}\n'
    'dependency_overrides:\n'
    '  zorphy_annotation:\n'
    '    path: ${_packageRoot().parent.uri.resolve('zorphy_annotation/').toFilePath()}\n',
  );
  writeProbeAnalysisOptions(fixture.path);
  Directory('${fixture.path}/lib').createSync();
  File('${fixture.path}/lib/emitted.dart').writeAsStringSync(
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
    "import 'package:zorphy/zorphy.dart';\n\n$out",
  );
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: fixture.path);
  expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  final analyze = Process.runSync('dart', [
    'analyze',
    '--fatal-infos',
    'lib/emitted.dart',
  ], workingDirectory: fixture.path);
  final output = '${analyze.stdout}${analyze.stderr}';
  // The gate is total, not `$`-escaping-only: `--fatal-infos` makes every
  // diagnostic fail it. `_withLintHeader` no longer suppresses
  // `unnecessary_cast` (issue #1113), and AGENTS.md §3.2 requires the emitted
  // code to be clean of it, so a warning here is an emitter defect.
  expect(analyze.exitCode, 0, reason: output);
}

/// The fixture: one entity carrying a `$`-bearing scalar and a `$`-bearing
/// nested value (so the nested path, a pointer with a second `/`, is covered as
/// well as the top-level one) AND a `$`-bearing principal key (so the
/// descriptor's `principalKeyField` getter is pinned), one COMPOSITE-key entity
/// whose `$`-bearing component lands in the `principalKey` map literal's KEY
/// slot (a string literal, unlike every other site which is a getter), plus a standalone
/// `@ZorphyIntent` with a `$`-bearing payload field (so the `toWire` payload
/// and digest map are pinned). Findings 1 & 2 of the review were exactly the
/// two paths a fixture without these would let slip through a green run.
const _source = r'''
part 'nodes.zorphy.dart';
@ZorphyEntity(principalKey: #$price)
class $Packed {
  final String $$all;
  final double $price;
  final $Money $cost;
  const $Packed({required this.$$all, required this.$price, required this.$cost});
}
@ZorphyValue()
class $Money {
  final double amount;
  const $Money({required this.amount});
}
@ZorphyEntity(principalKey: [#$price, #sku])
class $CompositePacked {
  final double $price;
  final String sku;
  const $CompositePacked({required this.$price, required this.sku});
}
@ZorphyIntent(replaySafe: true)
abstract class $PingIntent {
  String get $price;
}
''';

/// The raw splice that does not compile — each of these must be gone.
final _uncompilable = <String>[
  r"name: '$$all'",
  r"name: '$price'",
  r"jsonKey: '$$all'",
  r"jsonKey: '$price'",
  r"pointer: '/$$all'",
  r"pointer: '/$price'",
  r"pointer: '/$cost'",
  r"path: '/$$all'",
  r"path: '/$price'",
  r"path: '/$cost'",
  r"'/$$all/'",
  r"'/$cost/'",
  r"rawMap['$price']",
  r"wire['$price']",
  r"ops.containsKey('$price')",
  r"'\$price: ",
  // Finding 1: the descriptor's principalKeyField name.
  r"'$price',",
  // Review follow-up: the composite key map's KEY slot is a string literal,
  // so an unescaped component interpolates an undefined identifier. The map is
  // the DESCRIPTOR's `encodeKey` since #997 made `principalKey` a typed record
  // (a record LABEL is an identifier, so it needs no escaping).
  r"'$price': entity.$price",
  // Finding 2: the intent toWire payload / digest map key.
  r", '$price': ",
  r"{'$price': ",
];

void main() {
  group('zorphy#534 — a \$-bearing field name is escaped everywhere', () {
    late String out;

    setUpAll(() async {
      out = await _compose(_annotationImport + _source);
    });

    test('the emitted literals carry the escaped form', () {
      // Fields constants, one per `$`-bearing field.
      expect(out, contains(r"name: '\$\$all'"));
      expect(out, contains(r"jsonKey: '\$\$all'"));
      expect(out, contains(r"name: '\$price'"));
      // Each `$`-bearing field's pointer literal lives ONLY in its escaped
      // `static const` declaration (the #802 dedup); the descriptor and lens
      // reference the constant, never a fresh literal.
      expect(out, contains(r"static const String $$allPointer = '/\$\$all';"));
      expect(out, contains(r"static const String $costPointer = '/\$cost';"));
      expect(out, contains(r"static const String $pricePointer = '/\$price';"));
      expect(out, contains(r"pointer: Packed.$$allPointer,"));
      expect(out, contains(r"pointer: Packed.$costPointer,"));
      // Lens paths and resolver arms reference the same constant (the resolver
      // is the path a pointer round-trip dispatches through).
      expect(out, contains(r"path: Packed.$pricePointer,"));
      expect(out, contains(r"$costPointer =>"));
      expect(out, contains(r"pointer.startsWith('/\$cost/')"));
      // Boundary codec keys, patch envelope keys, and the toString label.
      expect(out, contains(r"rawMap['\$price']"));
      expect(out, contains(r"wire['\$price']"));
      expect(out, contains(r"ops.containsKey('\$price')"));
      expect(out, contains(r'\$\$all: '));
      expect(out, contains(r'\$price: '));
      // Finding 1: the descriptor's principalKeyField name is escaped.
      expect(out, contains(r"'\$price',"));
      // Review follow-up: the composite map's string-literal key is escaped
      // while its value stays the getter. Since #997 the composite identity is
      // a typed record, so the string-literal KEY lives on the descriptor's
      // `encodeKey` map rather than on `principalKey`.
      expect(out, contains(r"'\$price': entity.$price"));
      // Finding 2: the intent toWire payload / digest map key is escaped.
      expect(out, contains(r", '\$price': "));
      expect(out, contains(r"{'\$price': "));
    });

    test('no raw splice of a \$-bearing field name survives', () {
      for (final shape in _uncompilable) {
        expect(
          out,
          isNot(contains(shape)),
          reason: 'the uncompilable shape `$shape` is still emitted',
        );
      }
    });

    test('the composed library compiles clean under --fatal-infos', () {
      _expectAnalyzes(out);
    });
  });
}
