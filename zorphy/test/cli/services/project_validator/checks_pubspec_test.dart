// Paired test for
// zorphy/lib/src/cli/services/project_validator/checks_pubspec.dart:
// the pubspec dependency check must parse pubspec.yaml with a YAML parser so a
// column-0 `#` comment inside `dependencies:`/`dev_dependencies:` does not
// truncate the section and cause a false "not found" error (issue #1453).

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('zorphy_pubspec_');
    Directory('${temp.path}/lib').createSync();
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  /// Writes a pubspec.yaml and returns the dependency findings.
  List<ValidationFinding> depFindings(String pubspecYaml) {
    File('${temp.path}/pubspec.yaml').writeAsStringSync(pubspecYaml);
    return ProjectValidator(projectDir: temp.path)
        .validate()
        .findings
        .where(
          (f) =>
              f.message.contains('not found in dependencies') ||
              f.message.contains('No dependencies section'),
        )
        .toList();
  }

  test('a column-0 # comment inside dependencies does not hide later keys', () {
    // Regression: the hand-rolled `_yamlSectionLines` broke the section at the
    // column-0 comment (indent 0 == headerIndent 0) and reported zorphy as
    // missing. `package:yaml` must parse it and find every key.
    const pubspec = '''
name: pubspec_comment_probe
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
# a column-0 comment inside the section
  zorphy: ^3.11.0
  zorphy_annotation: ^3.11.0
dev_dependencies:
  # another column-0 comment
  build_runner: ^2.0.0
''';
    final findings = depFindings(pubspec);
    expect(
      findings,
      isEmpty,
      reason:
          'keys after a column-0 comment must still be found; got: '
          '${findings.map((f) => f.message).join(' | ')}',
    );
  });

  test(
    'a column-0 comment between dependency entries still finds all keys',
    () {
      const pubspec = '''
name: pubspec_comment_probe2
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.11.0
# trailing comment at column 0
  zorphy_annotation: ^3.11.0
dev_dependencies:
  build_runner: ^2.0.0
''';
      final findings = depFindings(pubspec);
      expect(
        findings,
        isEmpty,
        reason: 'got: ${findings.map((f) => f.message).join(' | ')}',
      );
    },
  );

  test('a genuinely missing dependency still reports an error', () {
    const pubspec = '''
name: pubspec_missing_probe
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.11.0
dev_dependencies:
  build_runner: ^2.0.0
''';
    final findings = depFindings(pubspec);
    expect(
      findings.any((f) => f.message.contains('zorphy_annotation')),
      isTrue,
      reason:
          'removing zorphy_annotation must still be reported (no false '
          "negative from the YAML rewrite)",
    );
  });
}
