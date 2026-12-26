// Regression for arrrrny/zorphy#1358 / #1366: the emitter must write generated
// parts that are a fixed point of the repo's `dart format` at the file's
// language version — the version the gate actually formats at.
//
// #1358 floored the builder to format at >= 3.13, but pub `dart_style 3.1.14`
// at 3.13 JOINS long `expected:` literals while the repo gate (at the file's
// 3.11 language version) SPLITS them — so the 3.13 floor itself made 3.11
// consumers emit joined text the gate rewrites (#1366). The 3.11 premise in
// the #1358 write-up (that 3.11 collapsed these) did not hold: at 3.11 the
// formatter splits them and matches the gate.
//
// The fix: format at the consumer's language version (no floor). This test
// fails on the old builder (3.13 join) and passes once the builder emits the
// 3.11-canonical split that the gate accepts.

@Timeout(Duration(minutes: 4))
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
  group('shared-part builder output is a fixed point of the repo dart format (#1358)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = makeSharedPartFixtureDir('test/.shared_part_1358_tmp');
      // A union with long subtype names: its boundary codec emits an
      // over-long `expected: 'String (one of: …)'` literal, the exact shape
      // that formats differently before and after language version 3.13.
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
        'class \$ZfaColumnNode implements \$Node {\n'
        '  const \$ZfaColumnNode();\n'
        '}\n\n'
        'class \$ZfaRowNode implements \$Node {\n'
        '  const \$ZfaRowNode();\n'
        '}\n\n'
        'class \$ZfaStackNode implements \$Node {\n'
        '  const \$ZfaStackNode();\n'
        '}\n\n'
        'class \$ZfaExpandedNode implements \$Node {\n'
        '  const \$ZfaExpandedNode();\n'
        '}\n\n'
        'class \$ZfaPaddingNode implements \$Node {\n'
        '  const \$ZfaPaddingNode();\n'
        '}\n\n'
        'class \$ZfaAlignNode implements \$Node {\n'
        '  const \$ZfaAlignNode();\n'
        '}\n',
      );
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('a 3.11 consumer writes the 3.11-canonical split the gate wants, not the 3.13 floor join (#1366)', () async {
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

      // #1366: the repo gate formats at the file's language version (3.11), so the
      // emitted part must be the 3.11-canonical split — a fixed point of the
      // formatter at 3.11 — not the 3.13 join the old floor forced.
      final consumerCanonical = DartFormatter(
        languageVersion: Version.parse('3.11.0'),
      ).format(emitted);
      expect(
        consumerCanonical,
        equals(emitted),
        reason:
            'builder output is not the canonical form at the consumer language '
            'version 3.11: it emitted the 3.13 join the removed floor forced '
            '(#1366)',
      );

      // And it must NOT be the 3.13 join — that is the exact bytes the 3.11
      // gate reformats back to the split (#1366).
      final joined313 = DartFormatter(languageVersion: Version.parse('3.13.0'))
          .format(emitted);
      expect(
        emitted,
        isNot(equals(joined313)),
        reason:
            'builder emitted the 3.13 join the removed floor forced; the 3.11 '
            'gate splits it, so regeneration is not clean (#1366)',
      );
    });
  });
}
