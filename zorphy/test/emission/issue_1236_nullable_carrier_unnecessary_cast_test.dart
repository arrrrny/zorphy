// Regression test for arrrrny/zorphy#1236: the polymorphic patch's `apply`
// writes each field through `PatchValue.valueOrNull` (already `V?`) into the
// target's `copyWith`. When the subtype's declared type is NULLABLE the cast
// cannot narrow, and `dart analyze --fatal-infos` reports it as
// `unnecessary_cast` on the generated part (the `--fatal-infos` gate that
// blocked arrrrny/dart_web_scraper's upgrade to 3.10.1).
//
// The IR is resolved from real Dart source through the analyzer, so the probe
// covers the production composer end to end, the shape `url_template.dart`
// reports: a polymorphic root whose nullable fields are inherited unchanged by
// every subtype.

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

/// The issue's reproduction shape: a polymorphic root carrying nullable
/// fields (`metadata`, `createdAt`) every subtype inherits unchanged, plus a
/// non-nullable `id` whose cast DOES narrow (`V?` -> `String`) and must stay.
const _urlTemplate =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $UrlTemplate {
  String get id;
  Map<String, Object?>? get metadata;
  DateTime? get createdAt;
}

@ZorphyEntity(principalKey: #id)
abstract class $BarcodeUrlTemplate implements $UrlTemplate {}

@ZorphyEntity(principalKey: #id)
abstract class $ProductUrlTemplate implements $UrlTemplate {
  String? get productTypeId;
}
''';

/// A leaf that covariant-narrows an inherited NULLABLE field: the patch
/// carries the root's `$Animal?` declaration, so `valueOrNull` is `Animal?`
/// while the leaf's public `copyWith` takes `$Dog?` (arrrrny/zorphy#1237).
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
  final root = Directory('test/.issue1236_tmp').absolute.path;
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
  final probe = Directory('test/.issue1236_tmp').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_nullable_carrier_1236\n'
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

/// The `emitted.dart:<line>` numbers the analyzer reported.
Set<int> _reportedLines(String output) =>
    RegExp(r'emitted\.dart:(\d+):')
        .allMatches(output)
        .map((m) => int.parse(m.group(1)!))
        .toSet();

/// The 1-based `emitted.dart` lines every occurrence of [needle] starts on.
///
/// The probe file is two header lines followed by [out], so an offset in
/// [out] maps to `newlines before it + 3`. Searching the raw text (rather
/// than one line at a time) survives `dart_style` wrapping the expression.
Set<int> _probeLinesOf(String out, String needle) {
  final lines = <int>{};
  for (
    var index = out.indexOf(needle);
    index != -1;
    index = out.indexOf(needle, index + 1)
  ) {
    lines.add('\n'.allMatches(out.substring(0, index)).length + 3);
  }
  return lines;
}

void main() {
  tearDownAll(() {
    final root = Directory('test/.issue1236_tmp');
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('nullable copyWith carrier casts (#1236)', () {
    test(
      'a nullable field inherited unchanged is written without a cast',
      () async {
        final ir = await _resolve({'nodes.dart': _urlTemplate});
        final out = const ArchetypeComposer().compose(ir);
        final tokens = _tokens(out);
        // `valueOrNull` is already `DateTime?`: the cast to the same nullable
        // type is the `unnecessary_cast` the issue reports.
        expect(
          tokens,
          contains(
            'createdAt: this.createdAt.isUnchanged ? target.createdAt '
            ': this.createdAt.valueOrNull,',
          ),
        );
        expect(
          tokens,
          isNot(contains('valueOrNull as DateTime?')),
          reason: 'a nullable target cannot be narrowed by a cast',
        );
        // A non-nullable target still narrows `String?` -> `String`.
        expect(
          tokens,
          contains(
            'id: this.id.isUnchanged ? target.id : this.id.valueOrNull as String,',
          ),
        );
      },
    );

    test('the emitted part analyzes clean under --fatal-infos', () async {
      final ir = await _resolve({'nodes.dart': _urlTemplate});
      final probe = await _analyzeProbe(const ArchetypeComposer().compose(ir));
      expect(probe.exitCode, 0, reason: probe.output);
    });

    test('a narrowed nullable leaf keeps its cast and type-checks', () async {
      final ir = await _resolve({'nodes.dart': _animal});
      final out = const ArchetypeComposer().compose(ir);
      // The carrier is the root's `Animal?` while this arm's public
      // `DogCopyWith` takes `Dog?`: the cast still narrows and must stay.
      expect(
        _tokens(out),
        contains(
          'pet: this.pet.isUnchanged ? target.pet '
          ': this.pet.valueOrNull as Dog?,',
        ),
      );
      final probe = await _analyzeProbe(out);
      // The lens emitter's `set` cast for a narrowed field is a pre-existing
      // gap outside this PR's scope, so only the apply arm is required clean.
      final applyLines = _probeLinesOf(out, 'valueOrNull as Dog?');
      expect(applyLines, isNotEmpty);
      expect(
        _reportedLines(probe.output).intersection(applyLines),
        isEmpty,
        reason: 'the narrowed apply arm must type-check:\n${probe.output}',
      );
    });
  });
}
