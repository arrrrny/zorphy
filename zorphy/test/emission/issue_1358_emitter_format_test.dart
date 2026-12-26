// Regression for arrrrny/zorphy#1358: the emitter must write generated parts
// that are a fixed point of the repo's `dart format`, not just of pub
// `dart_style 3.1.14` at the consumer's language version.
//
// #1232 pinned the builder to format at the consumer language version (3.11).
// But at 3.11, pub `dart_style 3.1.14` emits a *collapsed* canonical form for
// long `expected:` / `List.unmodifiable([...])` constructs, while the repo's
// `dart format` (the SDK, currently 3.14 — what the format gate runs) emits
// the *split* form and immediately reformats the collapsed output. So a 3.11
// consumer regenerating a part got bytes its own `dart format` rewrote — the
// regenerated file was dirty, and the gate went red (#1358).
//
// The fix: format at a language version where `dart_style 3.1.14` matches the
// repo's formatter (>= 3.13), emitting the repo-canonical split output, which
// is valid at the consumer's language version (formatting introduces no
// syntax). This test fails on the current builder (collapsed output) and passes
// once the builder emits the repo-canonical split output.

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

    test('a 3.11 consumer writes the repo-dart-format canonical (split), not the 3.11 pub collapsed form', () async {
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

      // The repo's `dart format` canonical for these constructs is the split
      // form, which `dart_style 3.1.14` reproduces at language version >= 3.13
      // (where it matches the SDK). The builder must emit that, so a
      // regeneration is a byte-clean no-op under the repo's formatter.
      final repoCanonical = DartFormatter(
        languageVersion: Version.parse('3.13.0'),
      ).format(emitted);
      expect(
        repoCanonical,
        equals(emitted),
        reason:
            'builder output is not a fixed point of the repo\'s `dart format` '
            'canonical: it emitted the collapsed 3.11 pub form that the repo '
            'formatter rewrites to the split form (#1358)',
      );

      // And it must NOT be the collapsed 3.11 pub form — that is the exact
      // bytes the repo formatter reformats.
      final collapsed311 = DartFormatter(
        languageVersion: Version.parse('3.11.0'),
      ).format(emitted);
      expect(
        emitted,
        isNot(equals(collapsed311)),
        reason:
            'builder emitted the collapsed 3.11 pub form; the repo `dart '
            'format` splits it, so regeneration is not clean (#1358)',
      );
    });
  });
}
