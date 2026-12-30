import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

/// The `ProjectValidator` behaviour suite, shared by its two registered homes:
/// the mirrored pair `test/cli/services/project_validator_test.dart` (AGENTS.md
/// rule 9) and `test/runtime/project_validator_test.dart` (the mutation sweep's
/// test target). One body, two entrypoints, so the pair and the sweep can never
/// disagree about what the source does.

/// Fixed UTC instant for the staleness fixtures (issue #1605): the validator
/// compares the source mtime against the generated mtimes, so both sides are
/// pinned to one base and the stale/quiet verdicts are time-invariant.
final DateTime _fixedBase = DateTime.utc(2026, 1, 15, 12, 0, 0);

void projectValidatorTests() {
  group('ProjectValidator', () {
    late Directory tempDir;
    late String tempPath;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('zorphy_pv_');
      tempPath = tempDir.path;
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    String pubspecPath() => '$tempPath/pubspec.yaml';

    void writePubspec(String content) =>
        File(pubspecPath()).writeAsStringSync(content);

    String writeFile(String relative, String content) {
      final file = File('$tempPath/$relative');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
      return file.path;
    }

    /// A pubspec with both sections, correct dependencies and build_runner.
    const validPubspec = '''
name: test_project
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.0.3
  zorphy_annotation: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''';

    /// An archetype-annotated source; [parts] are the part directives.
    String entitySource(
      String name, {
      String parts = '',
      String body = '',
      String annotation = '@ZorphyValue()',
      bool dollarPrefix = true,
      String imports =
          "import 'package:zorphy_annotation/zorphy_annotation.dart';",
    }) =>
        '''
$imports

$parts

$annotation
abstract class ${dollarPrefix ? '\$' : ''}$name {
$body
}
''';

    List<ValidationFinding> findingsOf(ValidationResult result) =>
        result.findings;

    ValidationResult validate() =>
        ProjectValidator(projectDir: tempPath).validate();

    // ---------------------------------------------------------------------
    // Part directives + generated files: the scaffolded project's shape.
    // ---------------------------------------------------------------------
    group('part directives and generated files', () {
      test(
        'a scaffolded entity with only the .zorphy.dart part and file is clean',
        () {
          writePubspec(validPubspec);
          writeFile(
            'lib/product.dart',
            entitySource('Product', parts: "part 'product.zorphy.dart';"),
          );
          File('$tempPath/lib/product.zorphy.dart').createSync();

          expect(findingsOf(validate()), isEmpty);
        },
      );

      test('a .g.dart part alone is not a Zorphy part', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/product.dart',
          entitySource('Product', parts: "part 'product.g.dart';"),
        );
        File('$tempPath/lib/product.g.dart').createSync();

        final findings = findingsOf(validate());
        expect(
          findings.where((f) => f.message.contains('Missing part directive')),
          hasLength(1),
        );
        expect(
          findings.where((f) => f.message.contains('does not exist')),
          hasLength(1),
        );
      });

      test('both parts and both files stay clean', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/order.dart',
          entitySource(
            'Order',
            parts: "part 'order.zorphy.dart';\npart 'order.g.dart';",
          ),
        );
        File('$tempPath/lib/order.zorphy.dart').createSync();
        File('$tempPath/lib/order.g.dart').createSync();

        expect(findingsOf(validate()), isEmpty);
      });

      test('one missing-part finding when neither part is declared and neither file exists', () {
        writePubspec(validPubspec);
        writeFile('lib/product.dart', entitySource('Product'));

        final missingParts = validate().findings
            .where((f) => f.message.contains('Missing part directive'))
            .toList();

        expect(missingParts, hasLength(1));
        expect(
          missingParts.single.message,
          "Missing part directive for 'product.zorphy.dart'",
        );
        expect(
          missingParts.single.fixSuggestion,
          "Add: part 'product.zorphy.dart';",
        );
        expect(missingParts.single.severity, ValidationSeverity.error);
      });

      test('a .g.dart file does not satisfy the missing-part check', () {
        writePubspec(validPubspec);
        writeFile('lib/product.dart', entitySource('Product'));
        File('$tempPath/lib/product.g.dart').createSync();

        expect(
          validate().findings.where(
            (f) => f.message.contains('Missing part directive'),
          ),
          hasLength(1),
        );
      });

      test('a generated .zorphy.dart without a part directive is reported', () {
        writePubspec(validPubspec);
        writeFile('lib/product.dart', entitySource('Product'));
        File('$tempPath/lib/product.zorphy.dart').createSync();

        // The new part-directive check (checks_parts.dart:41-48) requires the
        // directive on its own: a generated .zorphy.dart on disk does not
        // substitute for it, so exactly one missing-directive finding is
        // reported (finding on #1453).
        expect(
          validate().findings.where(
            (f) => f.message.contains('Missing part directive'),
          ),
          hasLength(1),
        );
      });

      test(
        'a declared .g.dart part alone is reported as a missing directive',
        () {
          writePubspec(validPubspec);
          writeFile(
            'lib/product.dart',
            entitySource('Product', parts: "part 'product.g.dart';"),
          );

          expect(
            validate().findings.where(
              (f) => f.message.contains('Missing part directive'),
            ),
            hasLength(1),
          );
        },
      );

      test(
        'a part for another library does not satisfy the directive check',
        () {
          writePubspec(validPubspec);
          writeFile(
            'lib/product.dart',
            entitySource('Product', parts: "part 'other.zorphy.dart';"),
          );

          expect(
            validate().findings.where(
              (f) => f.message.contains('Missing part directive'),
            ),
            hasLength(1),
          );
        },
      );

      test(
        'reports the generated .zorphy.dart file when it does not exist',
        () {
          writePubspec(validPubspec);
          writeFile(
            'lib/order.dart',
            entitySource(
              'Order',
              parts: "part 'order.zorphy.dart';\npart 'order.g.dart';",
            ),
          );

          final missing = validate().findings
              .where((f) => f.message.contains('does not exist'))
              .toList();

          expect(missing, hasLength(1));
          expect(
            missing.single.message,
            "Generated file 'order.zorphy.dart' does not exist",
          );
          expect(missing.single.severity, ValidationSeverity.error);
          expect(
            missing.single.fixSuggestion,
            'Run: dart run build_runner build --delete-conflicting-outputs',
          );
        },
      );

      test(
        'reports the .zorphy.dart file missing when only .g.dart exists',
        () {
          writePubspec(validPubspec);
          writeFile(
            'lib/product.dart',
            entitySource('Product', parts: "part 'product.g.dart';"),
          );
          File('$tempPath/lib/product.g.dart').createSync();

          expect(
            validate().findings.where(
              (f) => f.message.contains('does not exist'),
            ),
            hasLength(1),
          );
        },
      );

      test('does not report a missing .g.dart: it is not a Zorphy output', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/product.dart',
          entitySource('Product', parts: "part 'product.zorphy.dart';"),
        );
        File('$tempPath/lib/product.zorphy.dart').createSync();

        expect(
          validate().findings.where(
            (f) => f.message.contains('does not exist'),
          ),
          isEmpty,
        );
      });

      test('warns for a stale .zorphy.dart and never for a .g.dart', () {
        writePubspec(validPubspec);
        final sourcePath = writeFile(
          'lib/item.dart',
          entitySource(
            'Item',
            parts: "part 'item.zorphy.dart';\npart 'item.g.dart';",
          ),
        );
        File('$tempPath/lib/item.zorphy.dart')
          ..createSync()
          ..setLastModifiedSync(_fixedBase);
        File('$tempPath/lib/item.g.dart')
          ..createSync()
          ..setLastModifiedSync(_fixedBase);
        File(sourcePath)
            .setLastModifiedSync(_fixedBase.add(const Duration(minutes: 1)));

        final stale = validate().findings
            .where((f) => f.message.contains('stale'))
            .toList();

        expect(stale, hasLength(1));
        expect(
          stale.single.message,
          "'item.zorphy.dart' is stale (source is newer than generated)",
        );
        expect(stale.single.severity, ValidationSeverity.warning);
        expect(stale.single.fixSuggestion, 'Run: dart run build_runner build');
      });

      test('is quiet when generated files are newer than the source', () {
        writePubspec(validPubspec);
        final sourcePath = writeFile(
          'lib/item.dart',
          entitySource(
            'Item',
            parts: "part 'item.zorphy.dart';\npart 'item.g.dart';",
          ),
        );
        File('$tempPath/lib/item.zorphy.dart')
          ..createSync()
          ..setLastModifiedSync(_fixedBase);
        File('$tempPath/lib/item.g.dart')
          ..createSync()
          ..setLastModifiedSync(_fixedBase);
        File(
          sourcePath,
        ).setLastModifiedSync(_fixedBase.subtract(const Duration(minutes: 5)));

        expect(findingsOf(validate()), isEmpty);
      });

      test(
        'an unparseable source still finds a single-quoted part by search',
        () {
          writePubspec(validPubspec);
          writeFile(
            'lib/product.dart',
            "@ZorphyEntity class {\npart 'product.zorphy.dart';",
          );
          File('$tempPath/lib/product.zorphy.dart').createSync();

          expect(findingsOf(validate()), isEmpty);
        },
      );

      test(
        'an unparseable source still finds a double-quoted part by search',
        () {
          writePubspec(validPubspec);
          writeFile(
            'lib/product.dart',
            '@ZorphyEntity class {\npart "product.zorphy.dart";',
          );
          File('$tempPath/lib/product.zorphy.dart').createSync();

          expect(findingsOf(validate()), isEmpty);
        },
      );

      test('an unparseable source with only a .g.dart part is missing its '
          'Zorphy part', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/product.dart',
          "@ZorphyEntity class {\npart 'product.g.dart';",
        );
        File('$tempPath/lib/product.g.dart').createSync();

        expect(
          validate().findings.where(
            (f) => f.message.contains('Missing part directive'),
          ),
          hasLength(1),
        );
      });
    });

    // ---------------------------------------------------------------------
    // Pub dependency section.
    // ---------------------------------------------------------------------
    group('pub dependencies', () {
      test('a missing pubspec is one error with the exact message', () {
        final result = validate();

        final finding = result.findings.single;
        expect(finding.message, 'pubspec.yaml not found');
        expect(finding.severity, ValidationSeverity.error);
        expect(finding.filePath, tempPath);
        expect(
          finding.fixSuggestion,
          'Ensure you are in a Dart/Flutter project root.',
        );
      });

      test('no section error when only dev_dependencies exists', () {
        writePubspec('''
name: test_project
dev_dependencies:
  zorphy: ^3.0.3
  zorphy_annotation: ^3.0.3
  build_runner: ^2.0.0
''');

        expect(
          validate().findings.where(
            (f) => f.message.contains('No dependencies section'),
          ),
          isEmpty,
        );
      });

      test('a section error only when both sections are absent', () {
        writePubspec('name: test_project\n');

        final finding = validate().findings.single;
        expect(
          finding.message,
          'No dependencies section found in pubspec.yaml',
        );
        expect(finding.severity, ValidationSeverity.error);
        expect(finding.filePath, pubspecPath());
      });

      test('accepts zorphy declared in dev_dependencies', () {
        writePubspec('''
name: test_project
dev_dependencies:
  zorphy: ^3.0.3
  zorphy_annotation: ^3.0.3
  build_runner: ^2.0.0
''');

        expect(findingsOf(validate()), isEmpty);
      });

      test('accepts zorphy_annotation declared in dev_dependencies', () {
        writePubspec('''
name: test_project
dependencies:
  zorphy: ^3.0.3
dev_dependencies:
  zorphy_annotation: ^3.0.3
  build_runner: ^2.0.0
''');

        expect(findingsOf(validate()), isEmpty);
      });

      test('zorphy_annotation does not satisfy the zorphy check', () {
        writePubspec('''
name: test_project
dependencies:
  zorphy_annotation: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''');

        final messages = validate().findings.map((f) => f.message).toList();
        expect(
          messages,
          contains("'zorphy' not found in dependencies or dev_dependencies"),
        );
        expect(
          messages,
          isNot(
            contains(
              "'zorphy_annotation' not found in dependencies or dev_dependencies",
            ),
          ),
        );
      });

      test('a missing zorphy hint carries no forbidden version literal', () {
        writePubspec('''
name: test_project
dependencies:
  other: ^1.0.0
dev_dependencies:
  build_runner: ^2.0.0
''');

        final zorphyFinding = validate().findings.singleWhere(
          (f) => f.message.contains("'zorphy' not found"),
        );

        expect(
          zorphyFinding.fixSuggestion,
          "Add 'zorphy' to dependencies or dev_dependencies in pubspec.yaml",
        );
        expect(zorphyFinding.fixSuggestion, isNot(contains('^2.')));
        expect(zorphyFinding.fixSuggestion, isNot(contains('^3.')));
      });

      test('a missing zorphy_annotation hint carries no forbidden literal', () {
        writePubspec('''
name: test_project
dependencies:
  zorphy: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''');

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains("'zorphy_annotation' not found"),
        );

        expect(
          finding.fixSuggestion,
          "Add 'zorphy_annotation' to dependencies or dev_dependencies in pubspec.yaml",
        );
        expect(finding.fixSuggestion, isNot(contains('^2.')));
      });

      test('warns when build_runner is missing from dev_dependencies', () {
        writePubspec('''
name: test_project
dependencies:
  zorphy: ^3.0.3
  zorphy_annotation: ^3.0.3
''');

        final warning = validate().findings.singleWhere(
          (f) => f.severity == ValidationSeverity.warning,
        );

        expect(
          warning.message,
          "'build_runner' not found in dev_dependencies (required for code generation)",
        );
        expect(
          warning.fixSuggestion,
          'Add dev dependency: dart pub add dev:build_runner',
        );
      });

      test('build_runner in dependencies does not satisfy the dev check', () {
        writePubspec('''
name: test_project
dependencies:
  zorphy: ^3.0.3
  zorphy_annotation: ^3.0.3
  build_runner: ^2.0.0
''');

        expect(
          validate().findings.where(
            (f) => f.severity == ValidationSeverity.warning,
          ),
          hasLength(1),
        );
      });

      test('a commented-out dependency does not satisfy the check', () {
        writePubspec('''
name: test_project
dependencies:
  # zorphy: ^3.0.3
  # zorphy_annotation: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''');

        final messages = validate().findings.map((f) => f.message).toList();
        expect(
          messages,
          contains("'zorphy' not found in dependencies or dev_dependencies"),
        );
        expect(
          messages,
          contains(
            "'zorphy_annotation' not found in dependencies or dev_dependencies",
          ),
        );
      });

      test('a key with a space before the colon counts', () {
        writePubspec('''
name: test_project
dependencies:
  zorphy : ^3.0.3
  zorphy_annotation : ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''');

        expect(findingsOf(validate()), isEmpty);
      });

      test('a blank line inside a section does not end it', () {
        writePubspec('''
name: test_project
dependencies:
  zorphy: ^3.0.3

  zorphy_annotation: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''');

        expect(findingsOf(validate()), isEmpty);
      });

      test('a same-indent key ends the section', () {
        writePubspec('''
name: test_project
dependencies:
  other: ^1.0.0
zorphy: ^3.0.3
zorphy_annotation: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''');

        final messages = validate().findings.map((f) => f.message).toList();
        expect(
          messages,
          contains("'zorphy' not found in dependencies or dev_dependencies"),
        );
        expect(
          messages,
          contains(
            "'zorphy_annotation' not found in dependencies or dev_dependencies",
          ),
        );
      });

      test('an indented section under a scalar is a YAML parse error (finding on #1453)', () {
        writePubspec('''
name: test_project
  dependencies:
    other: ^1.0.0
zorphy: ^3.0.3
zorphy_annotation: ^3.0.3
dev_dependencies:
  build_runner: ^2.0.0
''');

        // Indenting `dependencies:` beneath the scalar `name` value is invalid
        // YAML: the new package:yaml parser reports a parse error and returns
        // without checking dependencies (checks_pubspec.dart:65-74), so the
        // missing-dependency message is NOT what surfaces (finding on #1453).
        final messages = validate().findings.map((f) => f.message).toList();
        expect(
          messages.any((m) => m.contains('Failed to parse pubspec.yaml')),
          isTrue,
          reason: 'got: $messages',
        );
      });

      test('an undecodable pubspec is reported, not thrown', () {
        File(pubspecPath()).writeAsBytesSync([0xff, 0xfe, 0x00]);

        final finding = validate().findings.singleWhere(
          (f) => f.message.startsWith('Failed to read pubspec.yaml'),
        );

        expect(finding.severity, ValidationSeverity.error);
        expect(finding.filePath, pubspecPath());
      });

      test('an unreadable pubspec is reported, not thrown', () {
        if (Platform.isWindows) return;
        final file = File(pubspecPath())..writeAsStringSync('name: x\n');
        Process.runSync('chmod', ['000', file.path]);

        final finding = validate().findings.singleWhere(
          (f) => f.message.startsWith('Failed to read pubspec.yaml'),
        );

        expect(finding.severity, ValidationSeverity.error);
        expect(finding.filePath, pubspecPath());
      });
    });

    // ---------------------------------------------------------------------
    // Scanned file accounting.
    // ---------------------------------------------------------------------
    group('scanned files', () {
      test('counts only non-generated .dart files', () {
        writePubspec(validPubspec);
        writeFile('lib/a.dart', entitySource('A'));
        writeFile('lib/b.g.dart', '');
        writeFile('lib/c.zorphy.dart', '');
        writeFile('lib/d.freezed.dart', '');
        writeFile('lib/e.txt', 'not dart');
        File('$tempPath/lib/a.g.dart').createSync();
        File('$tempPath/lib/a.zorphy.dart').createSync();

        expect(validate().filesScanned, 1);
      });

      test('a missing source directory is skipped', () {
        writePubspec(validPubspec);
        Directory('$tempPath/lib').createSync();
        File('$tempPath/lib/a.dart').writeAsStringSync('class A {}');

        final result = ProjectValidator(
          projectDir: tempPath,
          sourceDirs: const ['lib', 'missing'],
        ).validate();

        expect(result.filesScanned, 1);
      });

      test('scans nested directories recursively', () {
        writePubspec(validPubspec);
        writeFile('lib/src/deep/a.dart', 'class A {}');

        expect(validate().filesScanned, 1);
      });

      test('does not follow a symlinked descendant', () {
        writePubspec(validPubspec);
        writeFile('lib/a.dart', 'class A {}');
        final outside = Directory.systemTemp.createTempSync('zorphy_pv_out_');
        addTearDown(() {
          if (outside.existsSync()) outside.deleteSync(recursive: true);
        });
        File('${outside.path}/leak.dart').writeAsStringSync('class Leak {}');
        Link('$tempPath/lib/linked').createSync(outside.path);

        expect(validate().filesScanned, 1);
      });

      test('honours a custom sourceDirs list', () {
        writePubspec(validPubspec);
        writeFile('src/a.dart', 'class A {}');
        writeFile('lib/b.dart', 'class B {}');

        final result = ProjectValidator(
          projectDir: tempPath,
          sourceDirs: const ['src'],
        ).validate();

        expect(result.filesScanned, 1);
      });

      test('a directory named like a dart file is not counted', () {
        writePubspec(validPubspec);
        Directory('$tempPath/lib/not_a_file.dart').createSync(recursive: true);

        expect(validate().filesScanned, 0);
      });

      test('validatedDir is the project directory', () {
        writePubspec(validPubspec);
        expect(validate().validatedDir, tempPath);
      });

      test('every annotated file is checked', () {
        writePubspec(validPubspec);
        writeFile('lib/a.dart', entitySource('A'));
        writeFile('lib/b.dart', entitySource('B'));

        final missingParts = validate().findings
            .where((f) => f.message.contains('Missing part directive'))
            .toList();

        expect(missingParts, hasLength(2));
        expect(missingParts.map((f) => f.filePath).toSet(), {
          '$tempPath/lib/a.dart',
          '$tempPath/lib/b.dart',
        });
      });

      test('a file without a Zorphy annotation is scanned but not checked', () {
        writePubspec(validPubspec);
        writeFile('lib/plain.dart', 'class Plain {}');

        final result = validate();
        expect(result.filesScanned, 1);
        expect(result.findings, isEmpty);
      });
    });

    // ---------------------------------------------------------------------
    // Archetype `$` prefix (ZORPHY_E001).
    // ---------------------------------------------------------------------
    group('archetype prefix', () {
      test('reports an unprefixed archetype with the exact message', () {
        writePubspec(validPubspec);
        final sourcePath = writeFile(
          'lib/product.dart',
          entitySource(
            'Product',
            dollarPrefix: false,
            annotation: '@ZorphyEntity(principalKey: #id)',
            body: 'String get id;',
            parts: "part 'product.zorphy.dart';",
          ),
        );
        File('$tempPath/lib/product.zorphy.dart').createSync();

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E001'),
        );

        expect(
          finding.message,
          '[ZORPHY_E001] Invalid archetype declaration "Product" at '
          '$sourcePath:6:16.\n'
          '  --> fix: declare the archetype as `abstract class \$Product` so zorphy can emit `final class Product`.',
        );
        expect(finding.severity, ValidationSeverity.error);
        expect(finding.filePath, sourcePath);
        expect(
          finding.fixSuggestion,
          'declare the archetype as `abstract class \$Product`',
        );
      });

      test('a prefixed annotation is still recognised', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/product.dart',
          entitySource(
            'Product',
            dollarPrefix: false,
            imports: "import 'package:zorphy_annotation/zorphy_annotation.dart' as z;",
            annotation: '@z.ZorphyEntity(principalKey: #id)',
            body: 'String get id;',
            parts: "part 'product.zorphy.dart';",
          ),
        );
        File('$tempPath/lib/product.zorphy.dart').createSync();

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_E001')),
          hasLength(1),
        );
      });

      for (final archetype in const [
        'ZorphyEntity',
        'ZorphyValue',
        'ZorphyUnion',
        'ZorphyState',
        'ZorphyIntent',
      ]) {
        test('$archetype is an archetype decorator', () {
          writePubspec(validPubspec);
          writeFile(
            'lib/model.dart',
            entitySource(
              'Model',
              dollarPrefix: false,
              annotation: '@$archetype()',
              parts: "part 'model.zorphy.dart';",
            ),
          );
          File('$tempPath/lib/model.zorphy.dart').createSync();

          expect(
            validate().findings.where((f) => f.message.contains('ZORPHY_E001')),
            hasLength(1),
          );
        });
      }

      test('a non-archetype annotation is not reported', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/model.dart',
          entitySource(
            'Model',
            annotation: "@Deprecated('old')",
            parts: "part 'model.zorphy.dart';",
          ),
        );
        File('$tempPath/lib/model.zorphy.dart').createSync();

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_E001')),
          isEmpty,
        );
      });

      test('a prefixed non-archetype annotation is not reported', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/model.dart',
          entitySource(
            'Model',
            imports: "import 'package:meta/meta.dart' as m;",
            annotation: "@m.Deprecated('old')",
            parts: "part 'model.zorphy.dart';",
          ),
        );
        File('$tempPath/lib/model.zorphy.dart').createSync();

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_E001')),
          isEmpty,
        );
      });

      test('a non-class declaration is skipped', () {
        writePubspec(validPubspec);
        writeFile('lib/model.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'model.zorphy.dart';

@ZorphyEntity()
enum Model { a }
''');
        File('$tempPath/lib/model.zorphy.dart').createSync();

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_E001')),
          isEmpty,
        );
      });

      test('an unparseable source is not prefix-checked', () {
        writePubspec(validPubspec);
        writeFile('lib/model.dart', '@ZorphyEntity class {');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_E001')),
          isEmpty,
        );
      });

      test('a prefixed class is not reported', () {
        writePubspec(validPubspec);
        writeFile(
          'lib/model.dart',
          entitySource('Model', parts: "part 'model.zorphy.dart';"),
        );
        File('$tempPath/lib/model.zorphy.dart').createSync();

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_E001')),
          isEmpty,
        );
      });
    });

    // ---------------------------------------------------------------------
    // Generic entity (ZORPHY_W009, zorphy#1060).
    // ---------------------------------------------------------------------
    group('generic entity', () {
      void scaffold(String source) {
        writePubspec(validPubspec);
        writeFile('lib/page.dart', source);
        File('$tempPath/lib/page.zorphy.dart').createSync();
      }

      test('reports @ZorphyEntity on a class with type parameters', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'page.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Page<T> {
  String get id;
  T get data;
}
''');

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_W009'),
        );
        final path = '$tempPath/lib/page.dart';

        expect(
          finding.message,
          contains(
            '[ZORPHY_W009] Generic entity '
            '"\$Page<T>" at $path:6:16.',
          ),
        );
        expect(
          finding.message,
          contains('`@ZorphyValue<T>` or `@ZorphyState<T>`'),
        );
        expect(finding.severity, ValidationSeverity.warning);
        expect(finding.filePath, path);
        expect(
          finding.fixSuggestion,
          'use `@ZorphyValue` or `@ZorphyState` for a generic archetype',
        );
      });

      test('a generic value or state is not reported', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'page.zorphy.dart';

@ZorphyValue()
abstract class \$Box<T> {
  T get data;
}

@ZorphyState()
abstract class \$Slice<T> {
  T? get data;
}
''');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W009')),
          isEmpty,
        );
      });
    });

    // ---------------------------------------------------------------------
    // Concatenated principal key (ZORPHY_W006).
    // ---------------------------------------------------------------------
    group('concatenated principal key', () {
      String keyed({
        String principalKey = 'principalKey: #productKey',
        String body = '',
        String annotation = '@ZorphyEntity',
      }) =>
          '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

$annotation($principalKey)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  String get productKey;
$body
}
''';

      void scaffold(String source) {
        writePubspec(validPubspec);
        writeFile('lib/catalog_item.dart', source);
        File('$tempPath/lib/catalog_item.zorphy.dart').createSync();
      }

      test('reports a getter that concatenates two fields, exact message', () {
        scaffold(keyed(body: "  String get productKey => '\$sellerId|\$sku';"));

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_W006'),
        );
        final path = '$tempPath/lib/catalog_item.dart';

        expect(
          finding.message,
          '[ZORPHY_W006] \$CatalogItem models a multi-field identity as one '
          'concatenated String "productKey" (sellerId + sku) at '
          '$path:10:3.\n'
          '  --> fix: declare the components instead — `principalKey: [#sellerId, #sku]`.',
        );
        expect(finding.severity, ValidationSeverity.warning);
        expect(finding.filePath, path);
        expect(
          finding.fixSuggestion,
          'declare `principalKey: [#sellerId, #sku]`',
        );
      });

      test('reports a constructor field initializer', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: #productKey)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  String get productKey;
}

class \$CatalogItemImpl {
  \$CatalogItemImpl(this.sellerId, this.sku) : productKey = '\$sellerId|\$sku';
  final String sellerId;
  final String sku;
  final String productKey;
}
''');

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_W006'),
        );
        expect(finding.message, contains('sellerId + sku'));
      });

      test('reports a field initializer', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: #productKey)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  final String productKey = '\$sellerId|\$sku';
}
''');

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_W006'),
        );
        expect(finding.message, contains('sellerId + sku'));
      });

      test('reports a plus chain', () {
        scaffold(
          keyed(body: "  String get productKey => sellerId + sku + sellerId;"),
        );

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_W006'),
        );
        expect(finding.message, contains('(sellerId + sku)'));
      });

      test('reports a nested interpolation expression', () {
        scaffold(
          keyed(body: "  String get productKey => 'x\${sellerId}-\$sku';"),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          hasLength(1),
        );
      });

      test('a non-plus binary operator is not a concatenation', () {
        scaffold(
          keyed(body: '  int get productKey => sellerId.length - sku.length;'),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a single component is not reported', () {
        scaffold(keyed(body: "  String get productKey => 'id-\$sellerId';"));

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a repeated component is deduplicated', () {
        scaffold(
          keyed(body: "  String get productKey => '\$sellerId-\$sellerId';"),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a composite principal key list is not scalar', () {
        scaffold(
          keyed(
            principalKey: 'principalKey: [#sellerId, #sku]',
            body: "  String get productKey => '\$sellerId|\$sku';",
          ),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('no principalKey means nothing to check', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity()
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  String get productKey;
}

class Impl {
  String get productKey => '\$sellerId|\$sku';
}
''');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a string principalKey is not a scalar symbol', () {
        scaffold(
          keyed(
            principalKey: "principalKey: 'productKey'",
            body: "  String get productKey => '\$sellerId|\$sku';",
          ),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a non-principalKey named argument is ignored', () {
        scaffold(
          keyed(
            principalKey: 'discriminator: #productKey',
            body: "  String get productKey => '\$sellerId|\$sku';",
          ),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a positional annotation argument is ignored', () {
        scaffold(
          keyed(
            principalKey: '#productKey',
            body: "  String get productKey => '\$sellerId|\$sku';",
          ),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a prefixed archetype annotation still resolves its key', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

part 'catalog_item.zorphy.dart';

@z.ZorphyEntity(principalKey: #productKey)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  String get productKey;
}

class Impl {
  String get productKey => '\$sellerId|\$sku';
}
''');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          hasLength(1),
        );
      });

      test('a principal key starting with an uppercase letter resolves', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: #SellerId)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
}

class Impl {
  String get SellerId => '\$sellerId|\$sku';
}
''');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          hasLength(1),
        );
      });

      test('a principal key containing a digit resolves', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: #key1)
abstract class \$CatalogItem {
  String get a;
  String get b;
}

class Impl {
  String get key1 => '\$a|\$b';
}
''');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          hasLength(1),
        );
      });

      test('a block-bodied getter carries no initializer expression', () {
        scaffold(
          keyed(
            body: '''  String get productKey {
    return '\$sellerId|\$sku';
  }''',
          ),
        );

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a field without an initializer carries no expression', () {
        scaffold(keyed(body: '  late String productKey;'));

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a constructor initializer for another field is ignored', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: #productKey)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  String get productKey;
}

class Impl {
  Impl(this.sellerId, this.sku) : other = '\$sellerId|\$sku';
  final String sellerId;
  final String sku;
  final String other;
}
''');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a getter for another field is ignored', () {
        scaffold(keyed(body: "  String get other => '\$sellerId|\$sku';"));

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('literal text naming a field is not a component', () {
        scaffold(keyed(body: "  String get productKey => 'sellerId-\$sku';"));

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          isEmpty,
        );
      });

      test('a field declared in another class is a candidate component', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: #productKey)
abstract class \$CatalogItem {
  String get sellerId;
  String get sku;
  String get productKey;
}

class Other {
  String get sellerId => '';
  String get productKey => '\$sellerId|\$sku';
}
''');
        // The `productKey` getter lives in `Other`; `sellerId`/`sku` are
        // declared on the archetype, so the unit-wide candidate set still
        // contains them.
        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W006')),
          hasLength(1),
        );
      });
    });

    // ---------------------------------------------------------------------
    // @ZorphyIndex (issue #996): E007 on bad declarations, W001 on an
    // equality query no index can serve.
    // ---------------------------------------------------------------------
    group('indexes (issue #996)', () {
      void scaffold(String body) {
        writePubspec(validPubspec);
        writeFile('lib/listing.dart', body);
      }

      test('an index over an undeclared field is E007', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#missing)
abstract class \$Listing {
  String get id;
}
''');
        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E007'),
        );
        expect(finding.severity, ValidationSeverity.error);
        expect(finding.message, contains('missing'));
      });

      test('an empty @ZorphyIndex is E007', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([])
abstract class \$Listing {
  String get id;
}
''');
        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E007'),
        );
        expect(finding.message, contains('empty'));
        expect(finding.fixSuggestion, contains('at least one'));
      });

      test('an index on a subtype is E007: only the root owns a registry', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Parent {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#id)
abstract class \$Child extends \$Parent {
  String get id;
}
''');
        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_E007'),
        );
        expect(finding.message, contains('entity root'));
        expect(finding.fixSuggestion, contains('root entity'));
      });

      test('a principal-key component is inherently covered', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Listing {
  String get id;
}

void query() {
  ListingFields.id.equals('x');
}
''');
        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W001')),
          isEmpty,
        );
      });

      test('only a leading composite component is covered', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#sellerId, #sku])
abstract class \$Listing {
  String get id;
  String get sellerId;
  String get sku;
}

void query() {
  ListingFields.sku.equals('x');
}
''');
        final warning = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_W001'),
        );
        expect(warning.message, contains('sku'));
      });

      test('a bare receiver bound to a local is not an entity field', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Listing {
  String get id;
  int get price;
}

void helper(Object price) {
  price.equals(10);
}
''');
        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W001')),
          isEmpty,
        );
      });

      test('a repeated component is E007', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#id, #id])
abstract class \$Listing {
  String get id;
}
''');
        expect(
          validate().findings.where(
            (f) =>
                f.message.contains('ZORPHY_E007') &&
                f.message.contains('more than once'),
          ),
          isNotEmpty,
        );
      });

      test('an index on a subtype is E007', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Root {
  String get id;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#name)
abstract class \$Child implements \$Root {
  String get name;
}
''');
        expect(
          validate().findings.where(
            (f) =>
                f.message.contains('ZORPHY_E007') &&
                f.message.contains('entity root'),
          ),
          isNotEmpty,
        );
      });

      // ---- mutation survivors, batch 2 -------------------------------------
      // One case per mutant in this file's index checks. Each pins the arm the
      // mutant breaks, so a `==`/`!=` flip or a negated guard names its own
      // failure instead of hiding behind a sibling assertion.

      test('only an @ZorphyEntity\'s indexes are checked', () {
        // `_indexComponentsOf` gates on `typeName == 'ZorphyEntity'` and
        // returns null otherwise. Negated, ANY annotation makes the class an
        // entity, so an index on a plain class starts reporting.
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyIndex(#ghost)
class Plain {
  String get name;
}
''');
        expect(
          validate().findings.where(
            (f) => f.message.contains('declares no field'),
          ),
          isEmpty,
        );
      });

      test('a field on the concrete entity class covers an index', () {
        // `declaredFieldsOf` accepts `<Name>` AND `$<Name>`. Flipping the first
        // comparison skips the concrete class and loses its fields.
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#nickname)
abstract class \$Listing {
  String get id;
}

class Listing {
  String get nickname => '';
}
''');
        expect(
          validate().findings.where(
            (f) => f.message.contains('declares no field'),
          ),
          isEmpty,
        );
      });

      test('a distinct component list is not reported as repeated', () {
        // The dedupe arm is `if (!seen.add(component))`. Double-negated it
        // fires on the FIRST component, so every index reads as a duplicate.
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#sellerId)
abstract class \$Listing {
  String get id;
  String get sellerId;
}
''');
        expect(
          validate().findings.where(
            (f) => f.message.contains('more than once'),
          ),
          isEmpty,
        );
      });

      test('a local variable shadows a same-named entity field', () {
        // `_localNames` collects LOCAL variable declarations only: its guard
        // excludes fields and top-level variables. Negated, a real local stops
        // shadowing and a bare `price.equals(...)` becomes an entity query.
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Listing {
  String get id;
  int get price;
}

void helper() {
  final price = 10;
  price.equals(10);
}
''');
        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W001')),
          isEmpty,
        );
      });

      test('a two-dot receiver resolves through its <Entity>Fields prefix', () {
        // `<Entity>Fields.<field>.<field>` is a PropertyAccess whose inner
        // PrefixedIdentifier carries the entity prefix; the check keeps it and
        // drops a receiver that only LOOKS similar. A negated guard or a
        // `==`/`!=` flip swaps the two, so both polarities are asserted here.
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Listing {
  String get id;
  String get zone;
  String get city;
}

void query(Object other) {
  ListingFields.address.zone.equals('x');
  other.company.city.equals('x');
}
''');
        final warnings = validate().findings.where(
          (f) => f.message.contains('ZORPHY_W001'),
        );
        expect(warnings.where((f) => f.message.contains('zone')), hasLength(1));
        expect(warnings.where((f) => f.message.contains('city')), isEmpty);
      });
    });

    // Legacy composite-key base (ZORPHY_W007).
    // ---------------------------------------------------------------------
    group('legacy composite-key base', () {
      void scaffold(String source) {
        writePubspec(validPubspec);
        writeFile('lib/catalog_item.dart', source);
        File('$tempPath/lib/catalog_item.zorphy.dart').createSync();
      }

      test('flags a hierarchy still based on the untyped key map', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class \$CatalogItem implements ZorphyEntityBase<Map<String, Object?>> {
  String get sellerId;
  String get sku;
}
''');

        final finding = validate().findings.singleWhere(
          (f) => f.message.contains('ZORPHY_W007'),
        );

        expect(finding.severity, ValidationSeverity.warning);
        expect(finding.message, contains('Map<String, Object?>'));
        expect(finding.fixSuggestion, contains('<Entity>Key'));
      });

      test('a hierarchy based on its typed key record is not flagged', () {
        scaffold('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'catalog_item.zorphy.dart';

typedef CatalogItemKey = ({String sellerId, String sku});

@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class \$CatalogItem implements ZorphyEntityBase<CatalogItemKey> {
  String get sellerId;
  String get sku;
}
''');

        expect(
          validate().findings.where((f) => f.message.contains('ZORPHY_W007')),
          isEmpty,
        );
      });
    });
  });
}
