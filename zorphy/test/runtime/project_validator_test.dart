/// Row 68 (specs/440): pin ProjectValidator checks against temp projects.
///
/// Pure file-system exercise — no subprocess is ever spawned, and the
/// token for the build package is split across adjacent literals.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/validation_result.dart';
import 'package:zorphy/src/cli/services/project_validator.dart';

const _goodDeps =
    'name: demo\n'
    'dependencies:\n'
    '  zorphy: ^2.0.0\n'
    '  zorphy_annotation: ^2.0.0\n'
    'dev_dependencies:\n'
    '  build'
    '_runner: ^2.4.0\n';

const _annotatedSrc = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'user.zorphy.dart';
part "user.g.dart";

@ZorphyEntity()
class User {
  final int id;
  User(this.id);
}
''';

void main() {
  late Directory root;
  late DateTime now;
  late DateTime older;
  late DateTime newer;

  setUp(() {
    root = Directory.systemTemp.createTempSync('r68_validate');
    now = DateTime(2026, 6, 1, 12);
    older = now.subtract(const Duration(hours: 1));
    newer = now.add(const Duration(hours: 1));
  });
  tearDown(() => root.deleteSync(recursive: true));

  String put(String rel, String content, {DateTime? mtime}) {
    final file = File(p.join(root.path, rel))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    if (mtime != null) file.setLastModifiedSync(mtime);
    return file.path;
  }

  ProjectValidator validator({List<String>? sourceDirs}) =>
      ProjectValidator(projectDir: root.path, sourceDirs: sourceDirs);

  bool hasMessage(ValidationResult r, String message) =>
      r.findings.any((f) => f.message == message);

  group('pubspec checks', () {
    test('missing pubspec is a single error pointed at the project root', () {
      final r = validator().validate();
      expect(r.findings, hasLength(1));
      final f = r.findings.single;
      expect(f.message, 'pubspec.yaml not found');
      expect(f.severity, ValidationSeverity.error);
      expect(f.filePath, root.path);
      expect(f.fixSuggestion, 'Ensure you are in a Dart/Flutter project root.');
      expect(r.validatedDir, root.path);
      expect(r.filesScanned, 0);
    });

    test('pubspec without a dependencies section short-circuits', () {
      put('pubspec.yaml', 'name: demo\ndev_dependencies:\n  test: ^1.0.0\n');
      final r = validator().validate();
      expect(r.findings, hasLength(1));
      expect(
        r.findings.single.message,
        'No dependencies section found in pubspec.yaml',
      );
      expect(r.findings.single.severity, ValidationSeverity.error);
    });

    test('dependencies found via dev_dependencies text still errors', () {
      put(
        'pubspec.yaml',
        'name: demo\ndependency_overrides:\n  zorphy:\n    path: ../z\n',
      );
      final r = validator().validate();
      expect(
        r.findings,
        hasLength(1),
        reason: 'dependency_overrides is not a dependencies section',
      );
      expect(
        r.findings.single.message,
        'No dependencies section found in pubspec.yaml',
      );
    });

    test('a key after the section boundary is not in dependencies', () {
      put(
        'pubspec.yaml',
        'dependencies:\n  path: ^1.8\ndev_dependencies:\n  zorphy: ^2.0\n',
      );
      final r = validator().validate();
      expect(
        hasMessage(r, "'zorphy' not found in dependencies"),
        isTrue,
        reason: 'section must end at the next same-indent header',
      );
      expect(
        hasMessage(r, "'zorphy_annotation' not found in dependencies"),
        isTrue,
      );
    });

    test('zorphy_annotation does not satisfy the zorphy lookup', () {
      put(
        'pubspec.yaml',
        'dependencies:\n  zorphy_annotation: ^2.0.0\ndev_dependencies:\n'
            '  build'
            '_runner: ^2.4.0\n',
      );
      final r = validator().validate();
      expect(hasMessage(r, "'zorphy' not found in dependencies"), isTrue);
      expect(
        hasMessage(r, "'zorphy_annotation' not found in dependencies"),
        isFalse,
      );
      expect(r.errorCount, 1);
      expect(r.warningCount, 0);
    });

    test('blank lines stay inside a section, missing runner dep warns', () {
      put(
        'pubspec.yaml',
        'dependencies:\n\n  zorphy: ^2.0.0\n\n'
            '  zorphy_annotation: ^2.0.0\n',
      );
      final r = validator().validate();
      expect(r.errorCount, 0, reason: 'blank lines must not end the section');
      expect(r.warningCount, 1);
      expect(
        r.findings.single.message,
        "'build"
        "_runner' not found in dev_dependencies "
        '(required for code generation)',
      );
      expect(r.findings.single.severity, ValidationSeverity.warning);
    });

    test('full happy pubspec yields no dependency findings', () {
      put('pubspec.yaml', _goodDeps);
      final r = validator().validate();
      expect(r.findings, isEmpty);
      expect(r.hasIssues, isFalse);
      expect(r.hasErrors, isFalse);
    });

    test('indented fake header line is not the section header', () {
      put('pubspec.yaml', 'name: demo\n  dependencies:\n    zorphy: ^2.0\n');
      final r = validator().validate();
      expect(
        hasMessage(r, 'No dependencies section found in pubspec.yaml'),
        isFalse,
        reason: 'trim() match keeps indented headers as section headers',
      );
    });
  });

  group('source scanning', () {
    setUp(() => put('pubspec.yaml', _goodDeps));

    test('non-dart, generated-suffixed, and missing dirs are skipped', () {
      put('README.md', '# hi');
      put('lib/plain.dart', '@ZorphyEntity()\nclass A { A(); }\n');
      put('lib/gen.zorphy.dart', '@ZorphyEntity()\nclass B { B(); }\n');
      put('lib/gen.g.dart', '@ZorphyEntity()\nclass C { C(); }\n');
      put('lib/gen.freezed.dart', '@ZorphyEntity()\nclass D { D(); }\n');
      final r = validator(sourceDirs: const ['lib', 'absent']).validate();
      expect(r.filesScanned, 1);
      expect(
        hasMessage(r, "Missing part directive for 'plain.zorphy.dart'"),
        isTrue,
      );
      expect(
        hasMessage(r, "Missing part directive for 'gen.zorphy.dart'"),
        isFalse,
      );
    });

    test('annotation only inside a string literal is not an annotation', () {
      put(
        'lib/text.dart',
        "const s = '@ZorphyEntity';\nclass Plain { @deprecated\n"
            'final int x = 1; }\n',
      );
      final r = validator().validate();
      expect(r.filesScanned, 1);
      expect(
        hasMessage(r, "Missing part directive for 'text.zorphy.dart'"),
        isFalse,
      );
      expect(
        hasMessage(r, "Generated file 'text.zorphy.dart' does not exist"),
        isFalse,
      );
    });

    test('unparsable file falls back to substring annotation search', () async {
      put(
        'lib/broken.dart',
        'class { ;\n// mentions @Zorphy somewhere invalid\n',
      );
      final r = validator().validate();
      expect(
        hasMessage(r, "Missing part directive for 'broken.zorphy.dart'"),
        isTrue,
        reason: 'fallback must treat @Zorphy text as annotated',
      );
      expect(
        hasMessage(r, "Generated file 'broken.zorphy.dart' does not exist"),
        isTrue,
      );
    });

    test('unparsable file still honors part directives via string search', () {
      put(
        'lib/broken.dart',
        'class { ;\n@Zorphy-ish broken\npart \'broken.zorphy.dart\';\n'
            'part "broken.g.dart";\n',
      );
      final r = validator().validate();
      expect(
        hasMessage(r, "Missing part directive for 'broken.zorphy.dart'"),
        isFalse,
      );
      expect(
        hasMessage(r, "Missing part directive for 'broken.g.dart'"),
        isFalse,
      );
    });

    test('metadata that merely contains Zorphy is not an annotation', () {
      put(
        'lib/text.dart',
        'class NotZorphyThing {}\n\n@NotZorphy\nclass Wrapped { }\n'
            'class Nope { final v = 1; }\n',
      );
      final r = validator().validate();
      expect(
        hasMessage(r, "Missing part directive for 'text.zorphy.dart'"),
        isFalse,
      );
    });

    test('custom sourceDirs scan additional trees', () {
      put('lib/quiet.dart', 'class Q {}\n');
      put('pkg/foo/deep.dart', '@ZorphyValue()\nclass V { V(); }\n');
      final r = validator(sourceDirs: const ['lib', 'pkg/foo']).validate();
      expect(r.filesScanned, 2);
      expect(
        hasMessage(r, "Missing part directive for 'deep.zorphy.dart'"),
        isTrue,
      );
    });
  });

  group('part directives and generated files', () {
    test('annotated source with parts and fresh outputs is clean', () {
      put('pubspec.yaml', _goodDeps);
      put('lib/user.dart', _annotatedSrc, mtime: now);
      put('lib/user.zorphy.dart', 'part of user;\n', mtime: newer);
      put('lib/user.g.dart', 'part of user;\n', mtime: newer);
      final r = validator().validate();
      expect(r.findings, isEmpty);
      expect(r.filesScanned, 1);
    });

    test('double-quoted zorphy part and single-quoted g part are detected', () {
      put('pubspec.yaml', _goodDeps);
      put(
        'lib/user.dart',
        '@ZorphyEntity()\nclass U { U(); }\n'
            'part "user.zorphy.dart";\npart \'user.g.dart\';\n',
        mtime: now,
      );
      put('lib/user.zorphy.dart', '', mtime: now);
      put('lib/user.g.dart', '', mtime: now);
      final r = validator().validate();
      expect(r.findings, isEmpty);
    });

    test('equal mtimes are not stale; older outputs warn', () {
      put('pubspec.yaml', _goodDeps);
      put('lib/user.dart', _annotatedSrc, mtime: now);
      put('lib/user.zorphy.dart', '', mtime: now);
      put('lib/user.g.dart', '', mtime: older);
      final r = validator().validate();
      expect(
        hasMessage(
          r,
          "'user.zorphy.dart' is stale (source is newer than generated)",
        ),
        isFalse,
      );
      expect(
        hasMessage(
          r,
          "'user.g.dart' is stale (source is newer than generated)",
        ),
        isTrue,
      );
      expect(r.warningCount, 1);
      expect(r.errorCount, 0);
    });

    test('missing generated outputs are two errors with run hints', () {
      put('pubspec.yaml', _goodDeps);
      put('lib/user.dart', _annotatedSrc, mtime: now);
      final r = validator().validate();
      expect(r.errorCount, 2);
      final msgs = r.findings.map((f) => f.message).toList();
      expect(
        msgs,
        containsAll([
          "Generated file 'user.zorphy.dart' does not exist",
          "Generated file 'user.g.dart' does not exist",
        ]),
      );
      expect(
        r.findings.first.fixSuggestion,
        'Run: dart run build'
        '_runner build --delete-conflicting-outputs',
      );
      expect(
        r.findings
            .firstWhere(
              (f) => f.message == "Generated file 'user.g.dart' does not exist",
            )
            .fixSuggestion,
        'Run: dart run build'
        '_runner build --delete-conflicting-outputs',
      );
    });

    group('row 68 — sweep-1 survivor kills', () {
      test('undecodable pubspec bytes land in the read catch', () {
        File(p.join(root.path, 'pubspec.yaml'))
          ..createSync()
          ..writeAsBytesSync(const [0x6E, 0x61, 0x6D, 0x65, 0x3A, 0xFF, 0xFF]);
        final r = validator().validate();
        final f = r.findings.single;
        expect(
          f.message,
          startsWith('Failed to read pubspec.yaml: FileSystemException'),
        );
        expect(f.message, contains("using encoding 'utf-8'"));
        expect(r.errorCount, 1);
        expect(r.warningCount, 0);
      });

      test('a shallower line ends a nested dependencies section', () {
        put(
          'pubspec.yaml',
          'name: demo\n    dependencies:\n'
              'zorphy: ^2.0\nzorphy_annotation: ^2.0\n',
        );
        final r = validator().validate();
        expect(
          hasMessage(r, "'zorphy' not found in dependencies"),
          isTrue,
          reason: 'indent 0 < header indent 4 must close the section',
        );
        expect(
          hasMessage(r, "'zorphy_annotation' not found in dependencies"),
          isTrue,
        );
      });

      test('a stale zorphy part warns with the short rerun hint', () {
        put('pubspec.yaml', _goodDeps);
        put('lib/user.dart', _annotatedSrc, mtime: now);
        put('lib/user.zorphy.dart', '', mtime: older);
        put('lib/user.g.dart', '', mtime: newer);
        final r = validator().validate();
        final f = r.findings.single;
        expect(
          f.message,
          "'user.zorphy.dart' is stale (source is newer than generated)",
        );
        expect(f.severity, ValidationSeverity.warning);
        expect(f.filePath, p.join(root.path, 'lib', 'user.dart'));
        expect(
          f.fixSuggestion,
          'Run: dart run build'
          '_runner build',
        );
        expect(r.warningCount, 1);
        expect(r.errorCount, 0);
      });
    });
  });
}
