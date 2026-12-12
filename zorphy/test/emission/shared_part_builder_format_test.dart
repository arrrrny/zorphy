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
}
