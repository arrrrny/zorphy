import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/cli.dart';
import 'package:zorphy_migrator/src/exchangeable_detector.dart';
import 'package:zorphy_migrator/src/freezed_detector.dart';
import 'package:zorphy_migrator/src/mapping.dart';
import 'package:zorphy_migrator/src/model.dart';
import 'package:zorphy_migrator/src/rewriter.dart';

final fixturesDir = p.join(Directory.current.path, 'test', 'fixtures');

/// Fixtures that must convert to `expected.dart` byte-identically.
const convertibleFixtures = [
  'simple_class',
  'nullable_fields',
  'generics',
  'union',
  'union_annotations',
  'default_value',
  'json_key',
  'json_roundtrip',
];

/// Fixtures that must stay untouched and land in the report.
const reportOnlyFixtures = [
  'unfreezed',
  'custom_method',
  'assert_field',
  'json_converter_field',
];

void main() {
  group('golden fixtures', () {
    for (final name in convertibleFixtures) {
      test('$name converts byte-identical to expected.dart', () async {
        final dir = p.join(fixturesDir, name);
        final inputFile = p.join(dir, 'input.dart');
        final expected = File(p.join(dir, 'expected.dart')).readAsStringSync();

        final models = await FreezedDetector().detect([
          File(inputFile).absolute.path,
        ]);
        expect(
          models.where((m) => m.isMigratable),
          isNotEmpty,
          reason: 'no migratable class detected in $name',
        );

        final source = File(inputFile).readAsStringSync();
        final renderer = ZorphyRenderer(
          siblingClassNames: models.map((m) => m.name).toSet(),
        );
        final rewriter = Rewriter();
        final revised = rewriter.revise(
          source,
          replacementsFor(models, renderer.render),
        );

        expect(revised.trimRight(), expected.trimRight());
      });
    }

    for (final name in reportOnlyFixtures) {
      test('$name is report-only (untouched, manual item recorded)', () async {
        final dir = p.join(fixturesDir, name);
        final inputFile = File(p.join(dir, 'input.dart'));
        final source = inputFile.readAsStringSync();

        final models = await FreezedDetector().detect([
          inputFile.absolute.path,
        ]);
        expect(models, isNotEmpty, reason: 'no class detected in $name');

        final renderer = ZorphyRenderer(
          siblingClassNames: models.map((m) => m.name).toSet(),
        );
        final rewriter = Rewriter();
        final revised = rewriter.applySpans(
          source,
          replacementsFor(models, renderer.render),
        );

        // File content unchanged — nothing migratable was rewritten.
        expect(revised, source);
        // Every detected class carries at least one manual item.
        for (final m in models) {
          expect(
            m.manualItems,
            isNotEmpty,
            reason: '${m.name} should produce a manual item',
          );
        }
      });
    }
  });

  group('exchangeable fixtures (@ExchangeableObject/@ExchangeableEnum)', () {
    for (final name in [
      'exchangeable_object',
      'exchangeable_enum',
      'exchangeable_object_empty_ctor',
      'exchangeable_object_assert_body',
      'exchangeable_object_static_factory',
      'exchangeable_object_static_factory_doc',
      'exchangeable_object_static_factory_preserve',
      'exchangeable_object_static_factory_edge',
      'exchangeable_object_static_factory_generic',
    ]) {
      test('$name converts byte-identical to expected.dart', () async {
        final dir = p.join(fixturesDir, name);
        final inputFile = p.join(dir, 'input.dart');
        final expected = File(p.join(dir, 'expected.dart')).readAsStringSync();

        final models = await ExchangeableDetector().detect([
          File(inputFile).absolute.path,
        ]);
        expect(
          models.where((m) => m.isMigratable),
          isNotEmpty,
          reason: 'no migratable model detected in $name',
        );

        final source = File(inputFile).readAsStringSync();
        final renderer = ZorphyRenderer(
          siblingClassNames: models.map((m) => m.name).toSet(),
        );
        final rewriter = Rewriter();
        final revised = rewriter.applySpans(
          source,
          replacementsFor(models, renderer.render),
        );

        expect(revised.trimRight(), expected.trimRight());
      });
    }

    test('exchangeable_object_ctor_initializers is report-only (untouched, manual item recorded)', () async {
      final dir = p.join(fixturesDir, 'exchangeable_object_ctor_initializers');
      final inputFile = File(p.join(dir, 'input.dart'));
      final source = inputFile.readAsStringSync();

      final models = await ExchangeableDetector().detect([
        inputFile.absolute.path,
      ]);
      expect(models, isNotEmpty, reason: 'no class detected');

      final renderer = ZorphyRenderer(
        siblingClassNames: models.map((m) => m.name).toSet(),
      );
      final rewriter = Rewriter();
      final revised = rewriter.applySpans(
        source,
        replacementsFor(models, renderer.render),
      );

      // File content unchanged — nothing migratable was rewritten.
      expect(revised, source);
      // Every detected class carries at least one manual item.
      for (final m in models) {
        expect(
          m.manualItems,
          isNotEmpty,
          reason: '${m.name} should produce a manual item',
        );
      }
    });

    // Focused assertions for static-factory fixtures: manualItems must be
    // empty and informationalItems must record the preserved-factory reason.
    for (final name in [
      'exchangeable_object_static_factory',
      'exchangeable_object_static_factory_doc',
    ]) {
      test('$name has no manual items and records preserved-factory info', () async {
        final dir = p.join(fixturesDir, name);
        final inputFile = p.join(dir, 'input.dart');

        final models = await ExchangeableDetector().detect([
          File(inputFile).absolute.path,
        ]);
        expect(
          models.where((m) => m.isMigratable),
          isNotEmpty,
          reason: 'no migratable model detected in $name',
        );

        for (final m in models) {
          expect(
            m.manualItems,
            isEmpty,
            reason: '${m.name} must have no manual items',
          );
          expect(
            m.informationalItems,
            isNotEmpty,
            reason: '${m.name} must record a preserved-factory info item',
          );
          expect(
            m.informationalItems.every(
              (item) => item.reason.contains('preserved verbatim'),
            ),
            isTrue,
            reason:
                '${m.name} informational items should mention preserved factory',
          );
        }
      });
    }

    test(
      'detector strips the codegen `_` suffix and records dialects',
      () async {
        final inputFile = File(
          p.join(fixturesDir, 'exchangeable_object', 'input.dart'),
        );
        final models = await ExchangeableDetector().detect([
          inputFile.absolute.path,
        ]);
        final names = models.map((m) => m.name).toSet();
        expect(names, containsAll(['NavigationAction', 'URLRequest']));
        expect(
          models.every((m) => m.dialect == ModelDialect.exchangeableObject),
          isTrue,
        );
        // Fields carry types, required flags and constructor defaults.
        final navigation = models.singleWhere(
          (m) => m.name == 'NavigationAction',
        );
        final title = navigation.fields.singleWhere((f) => f.name == 'title');
        expect(title.defaultExpression, "'default-title'");
        expect(title.isRequired, isFalse);
        expect(
          navigation.fields.singleWhere((f) => f.name == 'request').isRequired,
          isTrue,
        );
        expect(
          navigation.fields.singleWhere((f) => f.name == 'request').type,
          'URLRequest_',
        );
      },
    );

    test(
      'enum detector preserves members and reports non-sequential wires',
      () async {
        final inputFile = File(
          p.join(fixturesDir, 'exchangeable_enum', 'input.dart'),
        );
        final models = await ExchangeableDetector().detect([
          inputFile.absolute.path,
        ]);
        final navigation = models.singleWhere(
          (m) => m.name == 'NavigationType',
        );
        expect(navigation.enumMembers, ['LINK_ACTIVATED', 'FORM_SUBMITTED']);
        expect(navigation.manualItems, isEmpty);
        expect(navigation.isMigratable, isTrue);

        // Non-sequential int wire values do NOT block the conversion — the
        // enum still migrates, but an informational item flags the wire glue.
        final networkServiceType = models.singleWhere(
          (m) => m.name == 'URLRequestNetworkServiceType',
        );
        expect(networkServiceType.enumMembers, [
          'DEFAULT',
          'VIDEO',
          'BACKGROUND',
        ]);
        expect(networkServiceType.isMigratable, isTrue);
        expect(networkServiceType.informationalItems, isNotEmpty);
        expect(
          networkServiceType.informationalItems.single.reason,
          contains('not sequential 0..n-1'),
        );
      },
    );
  });

  group('assert-only constructor body handling (#99)', () {
    /// Stages inline source as a minimal package and returns the absolute
    /// path of the staged input. Unresolved `@ExchangeableObject`
    /// annotations are tolerated — the detector matches by simple name,
    /// like the existing exchangeable fixtures.
    String stageInline(Directory scratch, String content) {
      final inputFile = File(p.join(scratch.path, 'input.dart'))
        ..writeAsStringSync(content);
      File(p.join(scratch.path, 'pubspec.yaml')).writeAsStringSync(
        'name: scratch_assert_99\n'
        'environment:\n'
        '  sdk: ">=3.8.0 <4.0.0"\n'
        'dependencies:\n'
        '  freezed_annotation: ^3.1.0\n',
      );
      final result = Process.runSync('dart', [
        'pub',
        'get',
      ], workingDirectory: scratch.path);
      if (result.exitCode != 0) {
        fail('pub get failed in scratch package: ${result.stderr}');
      }
      return inputFile.absolute.path;
    }

    test('assert-only bodies convert with a note; non-assert and mixed stay manual', () async {
      final scratch = Directory.systemTemp.createTempSync('zorphy_assert_99');
      try {
        final path = stageInline(scratch, r'''
@ExchangeableObject()
class MultiAssert_ {
  ///The left edge.
  double? left;

  ///The top edge.
  double? top;

  ///The width.
  double? width;

  ///The height.
  double? height;

  @ExchangeableObjectConstructor()
  MultiAssert_({this.left, this.top, this.width, this.height}) {
    assert(left == null || left >= 0);
    assert(top == null || top >= 0);
    assert(width == null || width >= 0);
    assert(height == null || height >= 0);
  }
}

@ExchangeableObject()
class DefaultComputation_ {
  ///The script source.
  String? source;

  ///The allowed origin rules (defaulted in the body).
  List<String>? allowedOriginRules;

  @ExchangeableObjectConstructor()
  DefaultComputation_({this.source, this.allowedOriginRules}) {
    this.allowedOriginRules = this.allowedOriginRules ?? const <String>['*'];
  }
}

@ExchangeableObject()
class MixedBody_ {
  ///A value.
  String? value;

  ///A normalized value.
  String? normalized;

  @ExchangeableObjectConstructor()
  MixedBody_({this.value, this.normalized}) {
    assert(value != null || normalized != null);
    this.normalized = this.normalized ?? this.value;
  }
}

@ExchangeableObject()
class EmptyBody_ {
  ///The template image.
  String templateImage;

  ///The extension identifier.
  String extensionIdentifier;

  @ExchangeableObjectConstructor()
  EmptyBody_({required this.templateImage, required this.extensionIdentifier});
}
''');
        final models = await ExchangeableDetector().detect([path]);

        // (1) Assert-only body (multiple asserts) -> converts, and an
        //     informational note records the dropped asserts. Fields are
        //     collected from the constructor parameters.
        final multiAssert = models.singleWhere((m) => m.name == 'MultiAssert');
        expect(
          multiAssert.isMigratable,
          isTrue,
          reason: 'an assert-only body must not block conversion',
        );
        expect(multiAssert.manualItems, isEmpty);
        expect(multiAssert.informationalItems, hasLength(1));
        expect(
          multiAssert.informationalItems.single.reason,
          contains('assert-only constructor body dropped'),
        );
        expect(multiAssert.fields.map((f) => f.name).toList(), [
          'left',
          'top',
          'width',
          'height',
        ]);

        // (2) Non-assert body (default-computation statement) -> stays
        //     manual; the custom-ctor manual item is recorded.
        final defaultComputation = models.singleWhere(
          (m) => m.name == 'DefaultComputation',
        );
        expect(
          defaultComputation.isMigratable,
          isFalse,
          reason: 'a non-assert body statement must stay manual',
        );
        expect(
          defaultComputation.manualItems.any(
            (mi) => mi.reason.contains('custom @ExchangeableObjectConstructor'),
          ),
          isTrue,
        );
        expect(defaultComputation.informationalItems, isEmpty);

        // (3) Mixed assert + non-assert statements -> stays manual (not all
        //     statements are asserts).
        final mixed = models.singleWhere((m) => m.name == 'MixedBody');
        expect(
          mixed.isMigratable,
          isFalse,
          reason: 'a body with any non-assert statement must stay manual',
        );
        expect(
          mixed.manualItems.any(
            (mi) => mi.reason.contains('custom @ExchangeableObjectConstructor'),
          ),
          isTrue,
        );

        // (4) Empty body with @ExchangeableObjectConstructor -> converts
        //     with NO informational note (#94 regression guard: an empty
        //     body is not assert-only and must not emit a note).
        final empty = models.singleWhere((m) => m.name == 'EmptyBody');
        expect(empty.isMigratable, isTrue);
        expect(empty.manualItems, isEmpty);
        expect(
          empty.informationalItems,
          isEmpty,
          reason: 'empty body must not emit an assert-only note (#94 guard)',
        );
      } finally {
        scratch.deleteSync(recursive: true);
      }
    });
  });

  group('CLI', () {
    late Directory scratch;

    setUp(() {
      scratch = Directory.systemTemp.createTempSync('zorphy_migrator_test');
    });

    tearDown(() {
      scratch.deleteSync(recursive: true);
    });

    /// Stages a fixture into a minimal valid Dart package — the migrator
    /// uses resolved AST, so a package context with freezed_annotation
    /// resolvable is required (by design; it errors with exit 2 otherwise).
    String stageFixture(String name) {
      final target = p.join(scratch.path, name);
      Directory(target).createSync(recursive: true);
      for (final file in Directory(p.join(fixturesDir, name)).listSync()) {
        // Only stage the freezed input — expected.dart is zorphy output
        // and must not be scanned as a migration source.
        if (file is File && p.basename(file.path) == 'input.dart') {
          file.copySync(p.join(target, p.basename(file.path)));
        }
      }
      File(p.join(target, 'pubspec.yaml')).writeAsStringSync(
        'name: scratch_$name\n'
        'environment:\n'
        '  sdk: ">=3.8.0 <4.0.0"\n'
        'dependencies:\n'
        '  freezed_annotation: ^3.1.0\n',
      );
      final result = Process.runSync('dart', [
        'pub',
        'get',
      ], workingDirectory: target);
      if (result.exitCode != 0) {
        fail('pub get failed in scratch package: ${result.stderr}');
      }
      return target;
    }

    test('--dry-run writes no files', () async {
      final dir = stageFixture('simple_class');
      final inputFile = File(p.join(dir, 'input.dart'));
      final before = inputFile.readAsBytesSync();

      final code = await MigratorCli().run(['migrate', dir, '--dry-run']);

      expect(code, MigratorCli.exitClean);
      expect(inputFile.readAsBytesSync(), before);
    });

    test('--apply rewrites the file in place', () async {
      final dir = stageFixture('simple_class');
      final inputFile = File(p.join(dir, 'input.dart'));

      final code = await MigratorCli().run(['migrate', dir, '--apply']);

      expect(code, MigratorCli.exitClean);
      final expected = File(
        p.join(fixturesDir, 'simple_class', 'expected.dart'),
      ).readAsStringSync();
      expect(inputFile.readAsStringSync().trimRight(), expected.trimRight());
    });

    test('--apply rewrites @ExchangeableObject files in place', () async {
      final dir = stageFixture('exchangeable_object');
      final inputFile = File(p.join(dir, 'input.dart'));

      final code = await MigratorCli().run(['migrate', dir, '--apply']);

      expect(code, MigratorCli.exitClean);
      final expected = File(
        p.join(fixturesDir, 'exchangeable_object', 'expected.dart'),
      ).readAsStringSync();
      expect(inputFile.readAsStringSync().trimRight(), expected.trimRight());
    });

    test('--apply rewrites @ExchangeableEnum files in place', () async {
      final dir = stageFixture('exchangeable_enum');
      final inputFile = File(p.join(dir, 'input.dart'));

      final code = await MigratorCli().run(['migrate', dir, '--apply']);

      expect(code, MigratorCli.exitClean);
      final expected = File(
        p.join(fixturesDir, 'exchangeable_enum', 'expected.dart'),
      ).readAsStringSync();
      expect(inputFile.readAsStringSync().trimRight(), expected.trimRight());
    });

    test(
      'directory without models warns and exits 1 instead of clean',
      () async {
        final dir = stageFixture('simple_class');
        File(p.join(dir, 'input.dart')).deleteSync();
        File(p.join(dir, 'plain.dart')).writeAsStringSync('class Plain {}\n');

        final code = await MigratorCli().run(['migrate', dir]);

        expect(code, MigratorCli.exitManualItems);
      },
    );

    test('--fail-on-manual exits 1 when manual items exist', () async {
      final dir = stageFixture('unfreezed');

      final code = await MigratorCli().run([
        'migrate',
        dir,
        '--apply',
        '--fail-on-manual',
      ]);

      expect(code, MigratorCli.exitManualItems);
      // Unmigratable file stays untouched.
      final expected = File(p.join(fixturesDir, 'unfreezed', 'expected.dart'))
          .readAsStringSync();
      expect(
        File(p.join(dir, 'input.dart')).readAsStringSync().trimRight(),
        expected.trimRight(),
      );
    });

    test('--report writes markdown with manual items and next steps', () async {
      final dir = stageFixture('custom_method');
      final reportFile = p.join(scratch.path, 'REPORT.md');

      final code = await MigratorCli().run([
        'migrate',
        dir,
        '--apply',
        '--report',
        reportFile,
      ]);

      expect(code, MigratorCli.exitClean);
      final report = File(reportFile).readAsStringSync();
      expect(report, contains('Needs manual attention (1)'));
      expect(report, contains('Money.format'));
      expect(report, contains('## Next steps'));
      expect(report, contains('*.freezed.dart'));
    });

    test('dry-run on directory recurses and skips generated files', () async {
      final dir = stageFixture('simple_class');
      // Plant a generated file that must be ignored.
      File(p.join(dir, 'ignored.freezed.dart'))
          .writeAsStringSync('// generated\n');
      File(p.join(dir, 'ignored.g.dart')).writeAsStringSync('// generated\n');

      final code = await MigratorCli().run(['migrate', dir]);
      expect(code, MigratorCli.exitClean);
      expect(
        File(p.join(dir, 'ignored.freezed.dart')).readAsStringSync(),
        '// generated\n',
      );
    });

    /// Runs the CLI with its stdout/stderr captured, so a test can assert on
    /// what the user actually sees instead of only on the exit code.
    Future<(int, String, String)> runCli(
      List<String> arguments, {
      Future<List<FreezedClassModel>> Function(List<String>)? detectModels,
    }) async {
      final out = _CapturedStdout();
      final err = _CapturedStdout();
      final cli = detectModels == null
          ? MigratorCli()
          : MigratorCli(detectModels: detectModels);
      final code = await IOOverrides.runZoned(
        () => cli.run(arguments),
        stdout: () => out,
        stderr: () => err,
      );
      final captured = (code, out.text, err.text);
      await out.close();
      await err.close();
      return captured;
    }

    test('--help prints the usage block and exits clean', () async {
      final (code, out, err) = await runCli(['--help']);
      expect(code, MigratorCli.exitClean);
      expect(
        out,
        'Usage:\n'
        '  zorphy_migrator migrate <path> [--dry-run] [--apply] '
        '[--report <file>] [--fail-on-manual]\n'
        '  zorphy_migrator --version\n'
        '\n',
      );
      expect(err, isEmpty);
    });

    test('an unknown flag reports the parser message and exits 2', () async {
      final (code, _, err) = await runCli(['migrate', 'x', '--bogus']);
      expect(code, MigratorCli.exitAnalysisError);
      expect(err, isNotEmpty);
    });

    test('a missing or unknown subcommand prints the usage line', () async {
      for (final arguments in [
        ['migrate'],
        ['not-migrate', 'x'],
      ]) {
        final (code, out, err) = await runCli(arguments);
        expect(code, MigratorCli.exitAnalysisError, reason: '$arguments');
        expect(out, isEmpty, reason: '$arguments');
        expect(
          err.trim(),
          'Usage: zorphy_migrator migrate <path> [--dry-run] [--apply] '
          '[--report <file>] [--fail-on-manual]',
          reason: '$arguments',
        );
      }
    });

    test('a target with no Dart files is reported, not migrated', () async {
      final empty = Directory.systemTemp.createTempSync('zorphy_empty');
      addTearDown(() => empty.deleteSync(recursive: true));

      final (code, _, err) = await runCli(['migrate', empty.path]);

      expect(code, MigratorCli.exitAnalysisError);
      expect(
        err,
        contains('No migratable Dart files found under ${empty.path}'),
      );
    });

    test('a single Dart file target is migrated', () async {
      final dir = stageFixture('simple_class');

      final (code, out, _) = await runCli([
        'migrate',
        p.join(dir, 'input.dart'),
      ]);

      expect(code, MigratorCli.exitClean);
      expect(out, contains('-@freezed'));
      expect(out, contains('+@ZorphyEntity'));
    });

    test('a non-Dart file target collects nothing', () async {
      final dir = stageFixture('simple_class');
      final readme = File(p.join(dir, 'README.md'))
        ..writeAsStringSync('# not a migration source\n');

      final (code, _, err) = await runCli(['migrate', readme.path]);

      expect(code, MigratorCli.exitAnalysisError);
      expect(err, contains('No migratable Dart files found under'));
    });

    test('a generated .g.dart file is not a migration source', () async {
      final dir = stageFixture('simple_class');
      File(p.join(dir, 'input.dart')).renameSync(p.join(dir, 'model.g.dart'));

      final (code, _, err) = await runCli(['migrate', dir]);

      expect(code, MigratorCli.exitAnalysisError);
      expect(err, contains('No migratable Dart files found under'));
    });

    test('files under a dot directory are skipped', () async {
      final dir = stageFixture('simple_class');
      final hidden = Directory(p.join(dir, '.hidden'))..createSync();
      File(p.join(dir, 'input.dart'))
          .renameSync(p.join(hidden.path, 'model.dart'));

      final (code, _, err) = await runCli(['migrate', dir]);

      expect(code, MigratorCli.exitAnalysisError);
      expect(err, contains('No migratable Dart files found under'));
    });

    test('a generated shared part file is not a migration source', () async {
      final dir = stageFixture('simple_class');
      File(p.join(dir, 'input.dart')).deleteSync();
      // A real generation banner marks it generated, so it is skipped (issue
      // #1459) and, with input.dart removed, nothing migratable remains. A
      // hand-written part with no banner is NOT skipped — covered in
      // cli_test and v3_correctness_test.
      File(p.join(dir, 'shared.part.dart')).writeAsStringSync(
        '// @generated\n'
        "part of 'library.dart';\n",
      );

      final (code, _, err) = await runCli(['migrate', dir]);

      expect(code, MigratorCli.exitAnalysisError);
      expect(err, contains('No migratable Dart files found under'));
    });

    test('a directory with Dart files but no models warns', () async {
      final dir = stageFixture('simple_class');
      File(p.join(dir, 'input.dart')).writeAsStringSync('class Plain {}\n');

      final (code, _, err) = await runCli(['migrate', dir]);

      expect(code, MigratorCli.exitManualItems);
      expect(
        err,
        contains(
          'WARNING: no @freezed or @ExchangeableObject/@ExchangeableEnum '
          'models found under $dir',
        ),
      );
    });

    test('dry-run prints the diff, apply prints none', () async {
      final dir = stageFixture('simple_class');

      final (dryCode, dryOut, _) = await runCli(['migrate', dir]);
      expect(dryCode, MigratorCli.exitClean);
      expect(dryOut, contains('-@freezed'));
      expect(dryOut, contains('+@ZorphyEntity'));

      final (applyCode, applyOut, _) = await runCli([
        'migrate',
        dir,
        '--apply',
      ]);
      expect(applyCode, MigratorCli.exitClean);
      expect(applyOut, isEmpty);
    });

    test(
      'the manual summary names the report file when one was written',
      () async {
        final dir = stageFixture('custom_method');
        final report = p.join(scratch.path, 'REPORT.md');

        final (code, out, err) = await runCli([
          'migrate',
          dir,
          '--report',
          report,
        ]);

        expect(code, MigratorCli.exitClean);
        expect(out, contains('Report written to $report'));
        expect(err, contains('need manual attention (see $report)'));
      },
    );

    test(
      'the manual summary points at --report when none was written',
      () async {
        final dir = stageFixture('custom_method');

        final (code, _, err) = await runCli(['migrate', dir]);

        expect(code, MigratorCli.exitClean);
        expect(
          err,
          contains('need manual attention (run with --report for details)'),
        );
      },
    );

    test(
      'an exchangeable report carries its notes and fork-codegen steps',
      () async {
        final dir = stageFixture('exchangeable_object');
        final report = p.join(scratch.path, 'REPORT.md');

        final (code, _, _) = await runCli(['migrate', dir, '--report', report]);

        expect(code, MigratorCli.exitClean);
        final text = File(report).readAsStringSync();
        expect(text, contains('## Converted classes (2)'));
        expect(text, contains(') — @ExchangeableObject'));
        expect(text, isNot(contains(') — @ExchangeableEnum')));
        expect(text, contains('fork codegen'));
      },
    );

    test('an exchangeable enum report names only its own annotation', () async {
      final dir = stageFixture('exchangeable_enum');
      final report = p.join(scratch.path, 'REPORT.md');

      final (code, _, _) = await runCli(['migrate', dir, '--report', report]);

      expect(code, MigratorCli.exitClean);
      final text = File(report).readAsStringSync();
      expect(text, contains(') — @ExchangeableEnum'));
      expect(text, isNot(contains(') — @ExchangeableObject')));
    });

    test('a freezed-only report has no fork-codegen next steps', () async {
      final dir = stageFixture('simple_class');
      final report = p.join(scratch.path, 'REPORT.md');

      final (code, _, _) = await runCli(['migrate', dir, '--report', report]);

      expect(code, MigratorCli.exitClean);
      final text = File(report).readAsStringSync();
      expect(text, contains('## Converted classes (1)'));
      expect(text, isNot(contains(') — @Exchangeable')));
      expect(text, isNot(contains('fork codegen')));
    });

    test('an analysis failure is reported and exits 2', () async {
      final dir = stageFixture('simple_class');

      final (code, _, err) = await runCli([
        'migrate',
        dir,
      ], detectModels: (_) => throw StateError('boom'));

      expect(code, MigratorCli.exitAnalysisError);
      expect(err, contains('Analysis error: Bad state: boom'));
    });
  });

  group('report model', () {
    test('manual items render file:line and reason', () {
      const item = ManualItem(
        filePath: '/x/y.dart',
        line: 12,
        construct: 'Foo.bar',
        reason: 'custom method',
      );
      expect(item.line, 12);
      expect(item.reason, contains('custom method'));
    });
  });

  group('escaping and idempotence (#368)', () {
    /// Renders [model] and returns the migrated source.
    String render(FreezedClassModel model) =>
        ZorphyRenderer(siblingClassNames: {model.name}).render(model);

    FreezedClassModel unionModel(List<FreezedField> variantFields) =>
        FreezedClassModel(
          name: 'Result',
          filePath: '/x/result.dart',
          typeParameters: const [],
          fields: const [],
          variants: [
            UnionVariant(
              className: 'Ok',
              factoryName: 'ok',
              fields: variantFields,
            ),
          ],
          hasFromJson: false,
          hasToJson: false,
          isUnfreezed: false,
          manualItems: const [],
          spanStart: 0,
          spanEnd: 0,
        );

    test(
      'a union variant field with a quote/backslash wire name stays valid Dart',
      () {
        // A @JsonKey whose wire name carries a quote and a backslash must
        // survive onto the concrete variant's `final` field without breaking
        // the literal (the escaping contract the code_builder migration keeps).
        final annotation = "@JsonKey(name: 'a\\\"b\\\\c')";
        final model = unionModel([
          FreezedField(
            name: 'label',
            type: 'String',
            isRequired: true,
            jsonKeyAnnotations: [annotation],
          ),
        ]);

        final source = render(model);
        expect(source, contains(annotation));
        final parse = parseString(content: source, throwIfDiagnostics: false);
        expect(
          parse.errors,
          isEmpty,
          reason: 'migrated union must parse cleanly',
        );
      },
    );

    test('rendering is deterministic across repeated calls', () {
      final model = unionModel([
        FreezedField(name: 'value', type: 'String', isRequired: true),
        FreezedField(name: 'code', type: 'int', isRequired: false),
      ]);
      final renderer = ZorphyRenderer(siblingClassNames: {model.name});
      expect(renderer.render(model), renderer.render(model));
    });

    test('a second migration of migrated output is a no-op', () async {
      // The migrated union output carries no @freezed model, so re-detecting
      // it yields nothing migratable — the codemod is idempotent.
      final model = unionModel([
        FreezedField(name: 'value', type: 'String', isRequired: true),
      ]);
      final migrated = render(model);

      final scratch = Directory.systemTemp.createTempSync('zorphy_idem_368');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final inputFile = File(p.join(scratch.path, 'result.dart'))
        ..writeAsStringSync(migrated);
      File(p.join(scratch.path, 'pubspec.yaml')).writeAsStringSync(
        'name: idem_368\n'
        'environment:\n'
        '  sdk: ">=3.8.0 <4.0.0"\n'
        'dependencies:\n'
        '  freezed_annotation: ^3.1.0\n',
      );
      final pubGet = Process.runSync('dart', [
        'pub',
        'get',
      ], workingDirectory: scratch.path);
      if (pubGet.exitCode != 0) {
        fail('pub get failed in scratch package: ${pubGet.stderr}');
      }

      final models = await FreezedDetector().detect([inputFile.absolute.path]);
      expect(
        models.where((m) => m.isMigratable),
        isEmpty,
        reason: 'migrated output must not re-migrate',
      );
    });
  });
}

/// A [Stdout] that keeps what was written to it, installed through
/// [IOOverrides] so the CLI's own `stdout`/`stderr` writes are asserted.
class _CapturedStdout implements Stdout {
  final StringBuffer _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  Encoding encoding = utf8;

  @override
  String lineTerminator = '\n';

  @override
  bool get hasTerminal => false;

  @override
  int get terminalColumns => 80;

  @override
  int get terminalLines => 24;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  IOSink get nonBlocking => this;

  @override
  void add(List<int> data) => _buffer.write(utf8.decode(data));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> get done async {}

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _buffer.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _buffer.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);
}
