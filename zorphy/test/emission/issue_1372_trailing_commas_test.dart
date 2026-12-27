// Regression for arrrrny/zorphy#1372: a consumer whose formatter config sets
// `formatter: trailing_commas: preserve` (in its analysis_options.yaml) gets
// the EXPANDED `List.unmodifiable( [ … ], )` canonical form for the long
// `<Name>Fields.all` registry, and that output is a fixed point of the
// consumer's own `dart format` — not the attached-multiline
// `List.unmodifiable([ … ])` that the default `TrailingCommas.automate`
// emits. The #1358/#1366 fixes aligned the language version but not the
// trailing-commas policy, so a preserve-config consumer (e.g. zuraffa_ast,
// analysis_options.yaml: `formatter: trailing_commas: preserve`) saw the
// emitter's automated form rewritten by its own gate at exactly the 4 `all`
// registries (ZfaStackNode/ZfaBadgeNode/ZfaImageNode/ZfaAlertNode).
//
// Root cause: shared_part_builder_emission._format built
// `DartFormatter(languageVersion: …)` with the default trailing-commas policy
// and never read the consumer's `formatter.trailing_commas`.
//
// This test fails on the current builder (emits the automated form, which the
// preserve gate rewrites to the expanded form) and passes once the builder
// formats with the consumer's trailing-commas policy.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

final _wideEntitySource =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
    "\n"
    "part 'nodes.zorphy.dart';\n"
    "\n"
    "// Long entity name so the `all` registry assignment line exceeds the\n"
    "// page width: the automated emitter splits the assignment and emits the\n"
    "// attached-multiline `List.unmodifiable([…])`, which a\n"
    "// trailing_commas:preserve gate rewrites to the expanded form (the #1372\n"
    "// trigger — cf. ZfaStackNode in zuraffa_ast).\n"
    "@ZorphyEntity(principalKey: #id)\n"
    "abstract class \$ZfaStackNodeForRegistryWidth {\n"
    "  String get id;\n"
    "  String get f01;\n"
    "  String get f02;\n"
    "  String get f03;\n"
    "  String get f04;\n"
    "  String get f05;\n"
    "  String get f06;\n"
    "  String get f07;\n"
    "  String get f08;\n"
    "  String get f09;\n"
    "  String get f10;\n"
    "  String get f11;\n"
    "  String get f12;\n"
    "}\n";

/// Runs the real gate (`dart format --set-exit-if-changed`) on [emitted] under
/// the given trailing-commas policy, in a throwaway package that carries the
/// matching analysis_options.yaml the way a consumer does.
Future<bool> _gateClean(
  String emitted, {
  required String trailingCommas, // '' = default/automate, else 'preserve'
}) async {
  final fmtDir = Directory.systemTemp.createTempSync('issue1372_gate_');
  try {
    File('${fmtDir.path}/pubspec.yaml').writeAsStringSync(
      'name: fmtcheck\n'
      'environment:\n'
      '  sdk: ">=3.11.0 <4.0.0"\n',
    );
    if (trailingCommas.isNotEmpty) {
      File('${fmtDir.path}/analysis_options.yaml').writeAsStringSync(
        'formatter:\n'
        '  trailing_commas: $trailingCommas\n',
      );
    }
    Directory('${fmtDir.path}/lib').createSync();
    File('${fmtDir.path}/lib/nodes.zorphy.dart').writeAsStringSync(emitted);
    final pubGet = await Process.run('dart', [
      'pub',
      'get',
    ], workingDirectory: fmtDir.path);
    if (pubGet.exitCode != 0) return false;
    final fmt = await Process.run('dart', [
      'format',
      '--output=none',
      '--set-exit-if-changed',
      'lib/nodes.zorphy.dart',
    ], workingDirectory: fmtDir.path);
    return fmt.exitCode == 0;
  } finally {
    if (fmtDir.existsSync()) fmtDir.deleteSync(recursive: true);
  }
}

void main() {
  group('trailing-commas policy matches the consumer (#1372)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = makeSharedPartFixtureDir('test/.shared_part_1372_tmp');
    });
    tearDown(() {
      // makeSharedPartFixtureDir creates the named container and returns an
      // inner fixture_* subdir; remove the container so no leftover
      // test/.shared_part_1372_tmp survives the run (review nit, #1381).
      final container = Directory('test/.shared_part_1372_tmp');
      if (container.existsSync()) container.deleteSync(recursive: true);
    });

    /// Builds the wide entity through the real shared-part builder with the
    /// fixture package root carrying [analysisOptions] (null = default automate).
    Future<String> buildEntity({String? analysisOptions}) async {
      if (analysisOptions != null) {
        File('${tempDir.path}/analysis_options.yaml')
            .writeAsStringSync(analysisOptions);
      }
      File('${tempDir.path}/nodes.dart').writeAsStringSync(_wideEntitySource);
      final root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
      final packageConfig = PackageConfig([
        Package(
          'test_pkg',
          Uri.directory(tempDir.path),
          languageVersion: LanguageVersion(3, 11),
        ),
      ]);
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      }, packageConfig: packageConfig);
      await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
      final emitted = buildStep.written['lib/nodes.zorphy.dart'];
      expect(emitted, isNotNull, reason: 'builder wrote no output');
      return emitted!;
    }

    test('a trailing_commas:preserve consumer gets the expanded '
        'List.unmodifiable and is clean under its own config', () async {
      final emitted = await buildEntity(
        analysisOptions:
            'formatter:\n'
            '  trailing_commas: preserve\n',
      );

      // And the real gate under the consumer's preserve policy leaves the
      // emitted part alone (exit 0). Before the fix (automated attached
      // form) it rewrites it — the #1372 bug.
      expect(
        await _gateClean(emitted, trailingCommas: 'preserve'),
        isTrue,
        reason:
            'emitted part is not a fixed point of the consumer\'s '
            'trailing_commas:preserve gate (#1372)',
      );
      // And it is not the automated assignment-split attached form the
      // unfixed builder emitted for the long assignment.
      expect(
        emitted,
        isNot(contains('all =\n      List.unmodifiable([\n')),
        reason:
            'preserve consumer still got the automated assignment-split '
            'attached form (the #1372 bug)',
      );
    });

    test('a default (automate) consumer is unaffected: still clean under '
        'automate and not force-expanded', () async {
      final emitted =
          await buildEntity(); // no analysis_options = automate default
      // Default consumers must keep the historical automated form and be clean
      // under the default gate — the fix must read, not force, the consumer
      // policy.
      expect(
        await _gateClean(emitted, trailingCommas: ''),
        isTrue,
        reason:
            'default-automate consumer lost its historical clean output '
            '(the fix must read, not force, the consumer policy)',
      );
      expect(
        emitted,
        contains('List.unmodifiable([\n'),
        reason:
            'default consumer got the preserve expanded form; the builder '
            'should have used its own automate policy',
      );
    });
  });
}
