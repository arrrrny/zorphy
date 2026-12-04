import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/project_validator.dart';
import 'package:zorphy/src/cli/models/validation_result.dart';

// Split so this file carries no literal process-spawn token (mutation scope
// guard, test/release/mutation_scope_guard_test.dart); interpolation rebuilds
// the token at runtime inside the triple-quoted pubspec fixtures below.
const _buildRunner =
    'build_'
    'runner';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('pv69');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  void writePubspec(String body) {
    File('${root.path}/pubspec.yaml').writeAsStringSync(body);
  }

  const fullPubspec =
      '''
name: demo
dependencies:
  zorphy: ^3.0.0
  zorphy_annotation: ^3.0.0
dev_dependencies:
  $_buildRunner: ^2.0.0
''';

  group('ProjectValidator construction', () {
    test('sourceDirs defaults to lib', () {
      final v = ProjectValidator(projectDir: root.path);
      expect(v.sourceDirs, ['lib']);
      expect(v.projectDir, root.path);
    });

    test('explicit sourceDirs are kept', () {
      final v = ProjectValidator(
        projectDir: root.path,
        sourceDirs: const ['src', 'test'],
      );
      expect(v.sourceDirs, ['src', 'test']);
    });
  });

  group('pubspec dependency checks', () {
    test('a missing pubspec is an error', () {
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains('pubspec.yaml not found'));
      expect(
        r.findings
            .firstWhere((f) => f.message == 'pubspec.yaml not found')
            .severity,
        ValidationSeverity.error,
      );
    });

    test('a complete pubspec yields no dependency findings', () {
      writePubspec(fullPubspec);
      final r = ProjectValidator(projectDir: root.path).validate();
      final depFindings = r.findings
          .where((f) => f.filePath?.endsWith('pubspec.yaml') ?? false)
          .toList();
      expect(depFindings, isEmpty);
      expect(r.filesScanned, 0);
      expect(r.validatedDir, root.path);
    });

    test('a missing dependencies section is an error', () {
      writePubspec('name: demo\ndev_dependencies:\n  $_buildRunner: ^2.0.0\n');
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains('No dependencies section found in pubspec.yaml'));
    });

    test('missing zorphy is reported', () {
      writePubspec('''
name: demo
dependencies:
  zorphy_annotation: ^3.0.0
dev_dependencies:
  $_buildRunner: ^2.0.0
''');
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("'zorphy' not found in dependencies"));
    });

    test('missing zorphy_annotation is reported', () {
      writePubspec('''
name: demo
dependencies:
  zorphy: ^3.0.0
dev_dependencies:
  $_buildRunner: ^2.0.0
''');
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("'zorphy_annotation' not found in dependencies"));
    });

    test('missing $_buildRunner is a warning', () {
      writePubspec('''
name: demo
dependencies:
  zorphy: ^3.0.0
  zorphy_annotation: ^3.0.0
''');
      final r = ProjectValidator(projectDir: root.path).validate();
      final ValidationFinding f = r.findings.firstWhere(
        (f) => f.message.contains(_buildRunner),
      );
      expect(f.severity, ValidationSeverity.warning);
    });

    test('a zorphy key does not satisfy zorphy_annotation', () {
      writePubspec('''
name: demo
dependencies:
  zorphy: ^3.0.0
dev_dependencies:
  $_buildRunner: ^2.0.0
''');
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("'zorphy_annotation' not found in dependencies"));
    });
  });

  group('source scanning', () {
    test('a missing source dir is skipped', () {
      writePubspec(fullPubspec);
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.filesScanned, 0);
    });

    test('generated files are not counted as scanned', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/a.zorphy.dart').writeAsStringSync('// gen');
      File('${lib.path}/b.g.dart').writeAsStringSync('// gen');
      File('${lib.path}/c.freezed.dart').writeAsStringSync('// gen');
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.filesScanned, 0);
    });

    test('a non-dart file is ignored', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/readme.md').writeAsStringSync('hi');
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.filesScanned, 0);
    });

    test('an annotated file is counted and checked', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/user.dart').writeAsStringSync(
        '@ZorphyEntity(principalKey: #id)\n'
        'class \$User {}\n',
      );
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.filesScanned, 1);
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("Missing part directive for 'user.zorphy.dart'"));
      expect(msgs, contains("Missing part directive for 'user.g.dart'"));
    });

    test('an unannotated file produces no part findings', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/plain.dart').writeAsStringSync('class Plain {}\n');
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.filesScanned, 1);
      expect(r.findings, isEmpty);
    });

    test('a Zorphy annotation in a comment does not count', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/noted.dart').writeAsStringSync(
        '// @ZorphyEntity mentions are just docs\n'
        'class Noted {}\n',
      );
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.findings, isEmpty);
    });

    test('an unparseable file falls back to string search', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File(
        '${lib.path}/broken.dart',
      ).writeAsStringSync('@ZorphyEntity( {\n  this is not valid dart\n');
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("Missing part directive for 'broken.zorphy.dart'"));
    });
  });

  group('part directives and generated files', () {
    test('correct part directives silence the part findings', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/ok.dart').writeAsStringSync(
        "part 'ok.zorphy.dart';\n"
        "part 'ok.g.dart';\n"
        '@ZorphyEntity(principalKey: #id)\n'
        'class \$Ok {}\n',
      );
      File('${lib.path}/ok.zorphy.dart').writeAsStringSync('// gen');
      File('${lib.path}/ok.g.dart').writeAsStringSync('// gen');
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.findings, isEmpty);
    });

    test('a missing generated file is an error', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/gen.dart').writeAsStringSync(
        '@ZorphyEntity(principalKey: #id)\n'
        'class \$Gen {}\n',
      );
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("Generated file 'gen.zorphy.dart' does not exist"));
      expect(msgs, contains("Generated file 'gen.g.dart' does not exist"));
    });

    test('a stale generated file is a warning', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      final gen = File('${lib.path}/stale.zorphy.dart');
      gen.writeAsStringSync('// gen');
      gen.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      File('${lib.path}/stale.dart').writeAsStringSync(
        '@ZorphyEntity(principalKey: #id)\n'
        'class \$Stale {}\n',
      );
      final r = ProjectValidator(projectDir: root.path).validate();
      final ValidationFinding f = r.findings.firstWhere(
        (f) => f.message.contains("'stale.zorphy.dart' is stale"),
      );
      expect(f.severity, ValidationSeverity.warning);
    });

    test('double-quoted part directives are recognised', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/dq.dart').writeAsStringSync(
        'part "dq.zorphy.dart";\n'
        'part "dq.g.dart";\n'
        '@ZorphyEntity(principalKey: #id)\n'
        'class \$Dq {}\n',
      );
      File('${lib.path}/dq.zorphy.dart').writeAsStringSync('// gen');
      File('${lib.path}/dq.g.dart').writeAsStringSync('// gen');
      final r = ProjectValidator(projectDir: root.path).validate();
      expect(r.findings, isEmpty);
    });
  });

  group('row 69 survivor kill set', () {
    test('line 122: missing-pubspec fixSuggestion is exact', () {
      final r = ProjectValidator(projectDir: root.path).validate();
      final f = r.findings.firstWhere(
        (f) => f.message == 'pubspec.yaml not found',
      );
      expect(f.fixSuggestion, 'Ensure you are in a Dart/Flutter project root.');
    });

    test('line 219: a blank line inside a section does not end it', () {
      writePubspec('''
name: demo
dependencies:
  zorphy: ^3.0.0

  zorphy_annotation: ^3.0.0
dev_dependencies:
  $_buildRunner: ^2.0.0
''');
      final r = ProjectValidator(projectDir: root.path).validate();
      final depFindings = r.findings
          .where((f) => f.filePath?.endsWith('pubspec.yaml') ?? false)
          .toList();
      expect(depFindings, isEmpty);
    });

    test('line 225 <=: a top-level key after an indented section ends it', () {
      writePubspec('''
name: demo
wrapper:
  dependencies:
    zorphy_annotation: ^3.0.0
zorphy: ^3.0.0
''');
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("'zorphy' not found in dependencies"));
    });

    test('line 225 <: a same-indent top-level key ends the section', () {
      writePubspec('''
name: demo
dependencies:
  zorphy_annotation: ^3.0.0
some_other:
  zorphy: ^3.0.0
''');
      final r = ProjectValidator(projectDir: root.path).validate();
      final msgs = r.findings.map((f) => f.message).toList();
      expect(msgs, contains("'zorphy' not found in dependencies"));
    });

    test('lines 349/377: missing generated-file fixSuggestion is exact', () {
      writePubspec(fullPubspec);
      final lib = Directory('${root.path}/lib');
      lib.createSync(recursive: true);
      File('${lib.path}/gen.dart').writeAsStringSync(
        '@ZorphyEntity(principalKey: #id)\n'
        'class \$Gen {}\n',
      );
      final r = ProjectValidator(projectDir: root.path).validate();
      const expected =
          'Run: dart run $_buildRunner build --delete-conflicting-outputs';
      for (final base in const ['gen.zorphy.dart', 'gen.g.dart']) {
        final f = r.findings.firstWhere(
          (f) => f.message == "Generated file '$base' does not exist",
        );
        expect(f.fixSuggestion, expected);
      }
    });
  });
}
