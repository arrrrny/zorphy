// Regression test for arrrrny/zorphy#1239: a composed part for a leaf that
// COVARIANT-narrows an inherited NULLABLE field does not compile in the
// generated lens `resolvePath` setter.
//
// `ZorphyLens<Animal, Object?>` types the setter's `value` as `Object?`, and
// the setter used to cast it to the ROOT's declaration (`Animal?`) while the
// dispatch arm's receiver is the concrete leaf `Dog`, whose `copyWith` takes
// the narrowed `Dog?`:
//
//     set: (root, value) => switch (root) {
//       Dog _node => _node.copyWith(pet: value as Animal?),
//     },
//
//     error - emitted.dart:81:44 - The argument type 'Animal?' can't be
//     assigned to the parameter type 'Dog?'. - argument_type_not_assignable
//
// The IR is resolved from real Dart source through the analyzer, so the probe
// covers the production `ArchetypeComposer` end to end.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../support/probe_analysis_options.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// The issue's reproduction shape, verbatim: the leaf narrows the inherited
/// nullable `pet` from `Animal?` to `Dog?`.
const _animal =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

@ZorphyEntity()
abstract class $Animal {
  $Animal? get pet;
}

@ZorphyEntity()
abstract class $Dog implements $Animal {
  @override
  $Dog? get pet;
}
''';

/// Writes [sources] into a fresh temp directory, resolves the library at
/// [libraryName] and hands its classes to [HierarchyResolver.resolveLibrary].
///
/// The fixture lives in-package so `package:zorphy_annotation` resolves, but
/// it is removed on every path — including a failed analysis.
Future<PolymorphicIr> _resolve(
  Map<String, String> sources, {
  String libraryName = 'nodes.dart',
}) async {
  final root = Directory('test/.issue1239_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  try {
    for (final entry in sources.entries) {
      File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
    }
    final libraryPath = '${fixture.path}/$libraryName';
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    try {
      final resolved =
          await collection
                  .contextFor(libraryPath)
                  .currentSession
                  .getResolvedLibrary(libraryPath)
              as ResolvedLibraryResult;
      return HierarchyResolver.resolveLibrary(resolved.element);
    } finally {
      await collection.dispose();
    }
  } finally {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  }
}

/// Collapses formatting whitespace (line wrapping) so assertions pin the
/// tokens the emitter chooses rather than the shape `dart_style` produces.
String _tokens(String source) => source.replaceAll(RegExp(r'\s+'), ' ');

/// Writes the composed part [out] into a probe package, analyzes it under
/// `--fatal-infos` and returns the analyzer's exit code and combined output.
Future<({int exitCode, String output})> _analyzeProbe(String out) async {
  final probe = Directory('test/.issue1239_tmp').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_lens_covariant_nullable_1239\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: ${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}\n',
  );
  writeProbeAnalysisOptions(fixture.path);
  Directory('${fixture.path}/lib').createSync();
  File('${fixture.path}/lib/emitted.dart').writeAsStringSync(
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n$out",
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
  return (
    exitCode: analyze.exitCode,
    output: '${analyze.stdout}${analyze.stderr}',
  );
}

void main() {
  tearDownAll(() {
    final root = Directory('test/.issue1239_tmp');
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('covariant-narrowed nullable lens setter (#1239)', () {
    test(
      'the setter cast targets the leaf declaration, not the root',
      () async {
        final ir = await _resolve({'nodes.dart': _animal});
        final out = const ArchetypeComposer().compose(ir);
        final tokens = _tokens(out);
        // The arm's receiver is `Dog`, whose `copyWith` takes `Dog?`.
        expect(
          tokens,
          contains('Dog _node => _node.copyWith(pet: value as Dog?)'),
        );
        // The root's `Animal?` is not assignable to the narrowed parameter.
        expect(tokens, isNot(contains('copyWith(pet: value as Animal?)')));
      },
    );

    test('the emitted part analyzes clean under --fatal-infos', () async {
      final ir = await _resolve({'nodes.dart': _animal});
      final probe = await _analyzeProbe(const ArchetypeComposer().compose(ir));
      expect(probe.exitCode, 0, reason: probe.output);
    });
  });
}
