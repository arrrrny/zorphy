// Regression for arrrrny/zorphy#584: the shared-part builder must write
// FORMATTED Dart, so a pure regeneration is a byte-clean no-op against the
// committed parts and consumers never need a `dart format` step after a
// generate.
//
// The builder used to assemble `part of` + lint header + the composer's
// fragment and hand it straight to `writeAsString`. The composer joins its
// individually-formatted fragments with a blank line, so the assembled source
// carries two blank lines between top-level declarations and over-long
// literals the formatter would wrap — exactly the diff issue #584 measured.
//
// This test drives the REAL builder (`zorphySharedPartBuilder`) over a fixture
// library, captures what it writes, and asserts the output is a fixed point of
// `DartFormatter`: formatting it again changes nothing. That is the property
// the issue asks for — regeneration is a no-op — pinned at the write boundary.

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

void main() {
  group('shared-part builder writes formatted Dart (#584)', () {
    late Directory tempDir;
    late LibraryElement root;
    late CapturingBuildStep buildStep;

    setUp(() async {
      tempDir = makeSharedPartFixtureDir('test/.shared_part_format_tmp');
      // A value with a long string field: the formatter wraps a long
      // `expected:`-style literal at 80 cols, the exact symptom #584 measured.
      File('${tempDir.path}/nodes.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n\n"
        '@ZorphyValue()\n'
        'abstract class \$Shape {\n'
        '  String get id;\n'
        '  String get expected;\n'
        '}\n',
      );
      root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
      buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('emitted source is a fixed point of DartFormatter', () async {
      await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);

      final written = buildStep.written['lib/nodes.zorphy.dart'];
      expect(written, isNotNull, reason: 'builder wrote no output');
      final emitted = written!;

      final formatter = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      );
      final reformatted = formatter.format(emitted);

      expect(
        reformatted,
        equals(emitted),
        reason:
            'builder output is not formatted — a regeneration would show '
            'a non-empty git diff until `dart format` runs (#584)',
      );
    });
  });

  // Regression for arrrrny/zorphy#1232: the consumer's language version is
  // what its own `dart format` resolves, and the formatter's style is
  // language-versioned (dart_style gates `useSoftOverflow` on >= 3.13). The
  // builder resolved the package with `PackageConfig.packageOf(inputId.uri)`,
  // but a build asset's uri is a `package:` uri, which `packageOf` answers
  // null for (it resolves filesystem uris against each package root) — so the
  // builder silently formatted with the latest style while a 3.11 consumer
  // re-wrapped the part. This drives the REAL builder with a real package
  // config at language version 3.11. The builder resolves that version (#1232)
  // but formats the part at max(consumer, 3.13) (#1358), so a 3.11 consumer
  // receives the repo-dart-format canonical output — valid at 3.11, but no
  // longer the collapsed 3.11 pub fixed point.
  group('shared-part builder formats 3.11 consumers repo-canonically (#1232/#1358)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = makeSharedPartFixtureDir('test/.shared_part_language_tmp');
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

    test('a 3.11 package writes repo-canonical output valid at 3.11', () async {
      final root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
      // The real package config shape `dart pub get` writes: the package
      // that owns the input, at the language version its pubspec resolves.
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
      expect(
        emitted,
        contains('zfa_expanded_node'),
        reason: 'fixture emitted no long union discriminator literal',
      );

      // #1358: the builder formats at max(consumer, 3.13), so a 3.11 consumer
      // gets the repo-dart-format canonical (split) output — a fixed point of
      // the repo formatter — not the collapsed 3.11 pub form.
      final repoCanonical = DartFormatter(
        languageVersion: Version.parse('3.13.0'),
      ).format(emitted);
      expect(
        repoCanonical,
        equals(emitted),
        reason:
            'builder output is not the repo `dart format` canonical; it '
            'emitted the collapsed 3.11 pub form the repo formatter reformats '
            '(#1358)',
      );

      // #1232: the output is still valid at the consumer's language version —
      // it parses at 3.11 (a 3.13-only syntax would throw here), and formatting
      // introduces no syntax. It is simply no longer the collapsed 3.11 fixed
      // point, which is the bug the repo gate exposed.
      expect(
        () => DartFormatter(languageVersion: Version(3, 11, 0)).format(emitted),
        returnsNormally,
        reason:
            'emitted source does not parse at the consumer language '
            'version 3.11 (#1232)',
      );
      expect(
        emitted,
        isNot(
          equals(
            DartFormatter(languageVersion: Version(3, 11, 0)).format(emitted),
          ),
        ),
        reason:
            'builder emitted the collapsed 3.11 pub form; the repo '
            'formatter splits it (#1358)',
      );
    });
  });
}
