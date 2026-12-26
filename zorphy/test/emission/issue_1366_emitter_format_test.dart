// Regression for arrrrny/zorphy#1366: a 3.11 consumer regenerating a union
// with a long discriminator list must get the `expected: 'String (one of: …)'`
// literal SPLIT onto its own line — the form the real `dart format` (SDK
// 3.14.0) wants at the file's language version (3.11) — not the joined form
// the #1358 floor (format at max(consumer, 3.13)) emitted.
//
// Root cause: the shared-part builder floored every consumer below 3.13 up to
// 3.13 (#1358). pub `dart_style 3.1.14` at 3.13 JOINS long `expected:`
// literals, but the repo gate runs at the file's language version (3.11 for
// zuraffa_ast) and SPLITS them — so a 3.11 consumer's regenerated part was
// dirty and `dart format --set-exit-if-changed` exited 1. The #1358 premise
// (that 3.11 collapsed these and needed 3.13) did not hold: at 3.11 the
// formatter splits them and matches the gate. The fix formats at the consumer
// language version, which is what the gate uses.
//
// This test fails on the current builder (joined, 3.13 floor) and passes once
// the builder formats 3.11 consumers at 3.11 (split, gate-clean).

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

void main() {
  group('long expected: wrapping matches the gate at the consumer langver (#1366)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = makeSharedPartFixtureDir('test/.shared_part_1366_tmp');
      // Exactly the #1358 fixture (proven to emit the `String (one of: …)`
      // expected and to share the 3.13-join/3.11-split divergence with the
      // real 24/10/12-tag ui_node unions; the E2E covers those real strings).
      File('${tempDir.path}/nodes.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n\n"
        '@ZorphyUnion()\n'
        'abstract class \$Node {\n'
        '  factory \$Node.column() = \$ZfaColumnNode;\n'
        '  factory \$Node.row() = \$ZfaRowNode;\n'
        '  factory \$Node.stack() = \$ZfaStackNode;\n'
        '  factory \$Node.expanded() = \$ZfaExpandedNode;\n'
        '  factory \$Node.padding() = \$ZfaPaddingNode;\n'
        '  factory \$Node.align() = \$ZfaAlignNode;\n'
        '}\n\n'
        'class \$ZfaColumnNode implements \$Node {\n  const \$ZfaColumnNode();\n}\n\n'
        'class \$ZfaRowNode implements \$Node {\n  const \$ZfaRowNode();\n}\n\n'
        'class \$ZfaStackNode implements \$Node {\n  const \$ZfaStackNode();\n}\n\n'
        'class \$ZfaExpandedNode implements \$Node {\n  const \$ZfaExpandedNode();\n}\n\n'
        'class \$ZfaPaddingNode implements \$Node {\n  const \$ZfaPaddingNode();\n}\n\n'
        'class \$ZfaAlignNode implements \$Node {\n  const \$ZfaAlignNode();\n}\n',
      );
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('a 3.11 consumer writes the long expected: split and clean under the '
        'real SDK dart format at langver 3.11', () async {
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

      final written = buildStep.written['lib/nodes.zorphy.dart'];
      expect(written, isNotNull, reason: 'builder wrote no output');
      final emitted = written!;

      // Sanity: the fixture must produce the LONG 24-tag expected string,
      // otherwise a joined form could be legitimate and this a false red.
      expect(
        emitted,
        contains('String (one of: zfa_column_node'),
        reason: 'fixture did not produce the long expected string',
      );
      expect(
        emitted,
        contains('zfa_align_node)'),
        reason: 'fixture did not produce the full expected string',
      );

      // The long expected: literal must be SPLIT onto its own line — the
      // 3.11-canonical form the real gate wants. The #1358 3.13 floor joins
      // it; that is the #1366 bug.
      expect(
        emitted,
        contains('expected:\n'),
        reason:
            'long expected: literal was joined on one line '
            '(the #1366 bug: builder formatted the 3.11 consumer at 3.13)',
      );

      // And the emitted bytes must be a fixed point of the formatter at the
      // consumer's language version (3.11) — which is what the gate uses and
      // what pub dart_style 3.1.14 reproduces identically to the real SDK
      // 3.14.0 at 3.11 for this construct.
      expect(
        emitted,
        equals(
          DartFormatter(languageVersion: Version.parse('3.11.0'))
              .format(emitted),
        ),
        reason:
            'emitted part is not the fixed point of the formatter at the '
            'consumer language version 3.11 (#1366)',
      );

      // And the real gate: the emitted part, formatted by the real `dart
      // format` (SDK 3.14.0) at the file's language version 3.11, must be
      // clean (exit 0). Before the fix the joined form exits 1 here.
      final fmtDir = Directory.systemTemp.createTempSync('issue1366_fmt_');
      try {
        File('${fmtDir.path}/pubspec.yaml').writeAsStringSync(
          'name: fmtcheck\nenvironment:\n  sdk: ">=3.11.0 <4.0.0"\n',
        );
        Directory('${fmtDir.path}/lib').createSync();
        File('${fmtDir.path}/lib/nodes.zorphy.dart').writeAsStringSync(emitted);
        final pubGet = await Process.run('dart', [
          'pub',
          'get',
        ], workingDirectory: fmtDir.path);
        expect(
          pubGet.exitCode,
          0,
          reason: 'temp pub get failed: ${pubGet.stderr}',
        );
        final fmt = await Process.run('dart', [
          'format',
          '--output=none',
          '--set-exit-if-changed',
          'lib/nodes.zorphy.dart',
        ], workingDirectory: fmtDir.path);
        expect(
          fmt.exitCode,
          0,
          reason:
              'real `dart format` (SDK 3.14.0) at langver 3.11 rewrote the '
              'emitted part — it is not gate-clean (#1366). '
              'stdout: ${fmt.stdout}',
        );
      } finally {
        if (fmtDir.existsSync()) fmtDir.deleteSync(recursive: true);
      }
    });
  });
}
