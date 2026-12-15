// Regression tests for issue #607: a `@ZorphyValue` leaf whose USER constructor
// carries field-formal defaults (`const $B({this.p = 'bp'})`) must be
// exposable through a `@ZorphyUnion` factory whose declaration omits those
// defaults — the shape zuraffa_core#76 row 6 needs
// (`sqlite({String tasksTable, …})` against a leaf defaulting every table
// name).
//
// The defect: `redirectCompatible` compared parameter NAMES only. `fromTrusted`
// is the all-supplied trusted seam — it declares every non-nullable field
// `required` (pinned by the release wire/mock suites) — so a declared optional
// parameter (`String p`) that maps to a `required` target parameter passed the
// names-only check and emitted a `const` redirect →
// `redirect_to_invalid_function_type`. Reproduced on 3.0.3 with a 30-line
// project.
//
// The fix routes that declaration to the body-factory path #291 already
// designed for "the target requires what the declaration omits": every
// declared parameter is forwarded by name and each omitted defaulted field is
// supplied from `ZorphyFieldIr.constructorDefault` at the call site.
// `fromTrusted` itself is unchanged.
//
// The IR is built from resolved analyzer elements and the composed output is
// compiled with `dart analyze --fatal-infos` against `package:zorphy_annotation`
// — the acceptance gate #290 and #291 established.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import '../support/probe_analysis_options.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [sources] and composes its v3 fragment, returning the IR and the
/// emitted source.
Future<(PolymorphicIr, String)> _compose(Map<String, String> sources) async {
  final root = Directory('test/.issue607_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final composed = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return (ir, composed);
}

String _tight(String out) => out
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(',)', ')')
    .replaceAll(',]', ']')
    .replaceAll(',}', '}');

/// Creates a probe package depending on this checkout's annotations, writes
/// [files] under `lib/`, and returns the fixture path.
Directory _probe(Map<String, String> files) {
  final probe = Directory('test/.issue607_analyze').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_607\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: ${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}\n',
  );
  writeProbeAnalysisOptions(fixture.path);
  Directory('${fixture.path}/lib').createSync();
  for (final entry in files.entries) {
    File('${fixture.path}/lib/${entry.key}').writeAsStringSync(entry.value);
  }
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: fixture.path);
  expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  return fixture;
}

/// Asserts the generated surface is clean under `dart analyze --fatal-infos`.
void _expectAnalyzes(String body) {
  final fixture = _probe({'emitted.dart': "$_annotationImport\n$body"});
  final analyze = Process.runSync('dart', [
    'analyze',
    '--fatal-infos',
    'lib/emitted.dart',
  ], workingDirectory: fixture.path);
  expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
}

/// The zuraffa_core#76 row-6 shape, reduced: a leaf defaulting every
/// non-nullable field, exposed through a factory that omits the defaults.
const _sqliteShape =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$Descriptor {
  const factory \$Descriptor.b({String p, String q}) = \$B;
}

@ZorphyValue()
class \$B implements \$Descriptor {
  const \$B({this.p = 'bp', this.q = 'bq'});
  final String p;
  final String q;
}
''';

/// A required-plus-defaulted leaf (`fileWal({required directoryPath,
/// schemaVersion = 1})`): the required field is forwarded, the defaulted one
/// falls back to the leaf's own value.
const _fileWalShape =
    '$_annotationImport'
    '''
part 'wal.zorphy.dart';

@ZorphyUnion()
abstract class \$Wal {
  const factory \$Wal.c({required String dir, int v}) = \$C;
}

@ZorphyValue()
class \$C implements \$Wal {
  const \$C({required this.dir, this.v = 1});
  final String dir;
  final int v;
}
''';

void main() {
  group('#607 union factory over a defaulted leaf — emitted source', () {
    test('a factory omitting a defaulted leaf param is a body factory, '
        'not a const redirect', () async {
      final (_, out) = await _compose({'nodes.dart': _sqliteShape});
      final tight = _tight(out);
      expect(
        tight,
        isNot(contains('=B.fromTrusted;')),
        reason:
            'the declaration omits `p`/`q`, which `fromTrusted` declares '
            '`required` — a redirect cannot accept the target\'s signature',
      );
      expect(
        tight,
        contains(
          "factoryDescriptor.b({Stringp='bp',Stringq='bq'})"
          '=>B.fromTrusted(p:p,q:q)',
        ),
        reason:
            'a body factory forwards each declared parameter by name and '
            'carries the leaf default the redirect used to infer from the '
            'target — without it the declaration is '
            '`missing_default_value_for_parameter`',
      );
    });

    test('fromTrusted carries the declared defaults (#1018 supersedes #607)', () async {
      final (_, out) = await _compose({'nodes.dart': _sqliteShape});
      expect(
        _tight(out),
        contains("constB.fromTrusted({this.p='bp',this.q='bq'});"),
        reason:
            'issue #1018 asks the trusted seam to carry the spec defaults too: '
            'it still takes every field explicitly when a caller has one, but '
            'a config archetype instantiates with no boilerplate',
      );
    });

    test(
      'a required field is forwarded while a defaulted one falls back to the '
      'leaf value',
      () async {
        final (_, out) = await _compose({'nodes.dart': _fileWalShape});
        expect(
          _tight(out),
          contains(
            'factoryWal.c({requiredStringdir,intv=1})'
            '=>C.fromTrusted(dir:dir,v:v)',
          ),
          reason:
              'every declared parameter is forwarded by name; the defaulted '
              'one carries the leaf default, the required one stays required',
        );
      },
    );

    test('a factory that omits the defaulted field supplies the leaf default', () async {
      const src =
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$D {
  const factory \$D.onlyDir({required String dir}) = \$E;
}

@ZorphyValue()
class \$E implements \$D {
  const \$E({required this.dir, this.v = 1});
  final String dir;
  final int v;
}
''';
      final (_, out) = await _compose({'nodes.dart': src});
      expect(
        _tight(out),
        contains(
          'factoryD.onlyDir({requiredStringdir})=>E.fromTrusted(dir:dir,v:1);',
        ),
        reason:
            'the #291 call-site default path: an omitted defaulted field is '
            'supplied from ZorphyFieldIr.constructorDefault',
      );
    });
  });

  group(
    '#607 union factory over a defaulted leaf — generated code compiles',
    () {
      test('Descriptor.b and Wal.c analyze clean', () async {
        final (_, body) = await _compose({'nodes.dart': _sqliteShape});
        _expectAnalyzes(body);
      }, timeout: const Timeout(Duration(minutes: 6)));

      test('a caller can rely on the leaf default at the call site', () async {
        final (_, body) = await _compose({'nodes.dart': _sqliteShape});
        final fixture = _probe({
          'emitted.dart': "$_annotationImport\n$body",
          'caller.dart':
              "import 'emitted.dart';\n"
              'final Descriptor partial = Descriptor.b(p: \'x\');\n'
              'final Descriptor full = Descriptor.b(p: \'x\', q: \'y\');\n'
              'final Descriptor none = Descriptor.b();\n'
              'String qOf(Descriptor d) => switch (d) { B b => b.q };\n'
              'String pOf(Descriptor d) => switch (d) { B b => b.p };\n'
              'void main() {\n'
              '  if (qOf(partial) != \'bq\') throw StateError(\'default dropped\');\n'
              '  if (qOf(full) != \'y\') throw StateError(\'explicit lost\');\n'
              '  if (pOf(none) != \'bp\' || qOf(none) != \'bq\') {\n'
              '    throw StateError(\'no-arg defaults dropped\');\n'
              '  }\n'
              '}\n',
        });
        final analyze = Process.runSync('dart', [
          'analyze',
          '--fatal-infos',
          'lib',
        ], workingDirectory: fixture.path);
        expect(
          analyze.exitCode,
          0,
          reason: '${analyze.stdout}${analyze.stderr}',
        );
        final run = Process.runSync('dart', [
          'run',
          'lib/caller.dart',
        ], workingDirectory: fixture.path);
        expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
      }, timeout: const Timeout(Duration(minutes: 6)));
    },
  );

  // Review findings on #609 (coderabbitai[bot]) — each pins a shape the
  // original #607 fix got wrong.
  group('#609 review findings — body-path defaults and redirect safety', () {
    test('a nullable optional parameter keeps the leaf default on the body '
        'path (finding: preserve nullable defaults)', () async {
      // `b({String p, String? q})` over a leaf defaulting both: `fromTrusted`
      // requires `p`, so the factory is a body factory. `q` is nullable and
      // the declaration leaves it default-less — it must still carry the
      // leaf's `q = 'bq'` as a SIGNATURE default (an explicit `q: null` stays
      // valid), not forward `null` and drop the default.
      const src =
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$U {
  const factory \$U.b({String p, String? q}) = \$B;
}

@ZorphyValue()
class \$B implements \$U {
  const \$B({this.p = 'bp', this.q = 'bq'});
  final String p;
  final String? q;
}
''';
      final (_, out) = await _compose({'nodes.dart': src});
      expect(
        _tight(out),
        contains(
          "factoryU.b({Stringp='bp',String?q='bq'})"
          '=>B.fromTrusted(p:p,q:q)',
        ),
        reason:
            'the nullable `q` carries the leaf default as a signature default '
            'so `U.b()` does not silently drop `bq`',
      );
    });

    test('a redirect that would carry an inferred default takes the body path '
        '(finding: reject redirects with inferred defaults)', () async {
      // `b({String p}) = $B` against a NULLABLE leaf field `String? p`
      // defaulted to `'bp'`: inference adds `p = 'bp'`, but `p` is not a
      // required target name, so a names-only check still permits a redirect —
      // emitting `const factory U.b({String p = 'bp'}) = B.fromTrusted;`,
      // which Dart rejects (`default_value_in_redirecting_factory`).
      const src =
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$U {
  const factory \$U.b({String p}) = \$B;
}

@ZorphyValue()
class \$B implements \$U {
  const \$B({this.p = 'bp'});
  final String? p;
}
''';
      final (_, out) = await _compose({'nodes.dart': src});
      final tight = _tight(out);
      expect(
        tight,
        isNot(contains('constfactoryU.b({Stringp')),
        reason: 'a redirecting factory cannot carry an explicit default',
      );
      expect(
        tight,
        contains("factoryU.b({Stringp='bp'})=>B.fromTrusted(p:p)"),
        reason: 'the inferred default routes to a body factory instead',
      );
      _expectAnalyzes(out);
    });

    test('a forwarded default that names the leaf\'s static member is refused '
        '(finding: forwarded defaults must resolve in the union scope)', () async {
      // The leaf's `static const defaultP` is NOT re-declared in the generated
      // leaf, so emitting `factory U.b({String p = defaultP})` would not
      // compile. Generation refuses with a diagnostic instead.
      const src =
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class \$U {
  const factory \$U.b({String p}) = \$B;
}

@ZorphyValue()
class \$B implements \$U {
  static const defaultP = 'bp';
  const \$B({this.p = defaultP});
  final String p;
}
''';
      await expectLater(
        _compose({'nodes.dart': src}),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            allOf(contains('defaultP'), contains('static member')),
          ),
        ),
      );
    });

    test('a forwarded default naming a library-level constant is allowed '
        '(finding: do not reject library-level constants as leaf statics)', () async {
      // `kDefault` is a library-level constant, visible in the generated shared
      // part, so the union factory can resolve it. The previous check rejected
      // every bare identifier; generation must now allow this through.
      const src =
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

const kDefault = 'bp';

@ZorphyUnion()
abstract class \$U {
  const factory \$U.b({String p}) = \$B;
}

@ZorphyValue()
class \$B implements \$U {
  const \$B({this.p = kDefault});
  final String p;
}
''';
      await expectLater(_compose({'nodes.dart': src}), completes);
    });
  });
}
