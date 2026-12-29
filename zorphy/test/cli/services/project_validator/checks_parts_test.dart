// Paired test for
// zorphy/lib/src/cli/services/project_validator/checks_parts.dart:
// the part-directive check must ALWAYS require the `part '<base>.zorphy.dart';`
// directive, even when a stale generated .zorphy.dart file exists on disk
// (issue #1453: the old `!hasZorphyPart && !hasZorphyFile` guard reported a
// silent pass in exactly that case).

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

const _pubspec = '''
name: parts_probe
environment:
  sdk: '>=3.0.0 <4.0.0'
dependencies:
  zorphy: ^3.11.0
  zorphy_annotation: ^3.11.0
dev_dependencies:
  build_runner: ^2.0.0
''';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('zorphy_parts_');
    File('${temp.path}/pubspec.yaml').writeAsStringSync(_pubspec);
    Directory('${temp.path}/lib').createSync();
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  /// Writes `lib/entity.dart` with the given source and an optional stale
  /// `lib/entity.zorphy.dart`, returns the part-directive findings.
  List<ValidationFinding> partFindings({
    required String entitySource,
    bool staleGeneratedFile = false,
  }) {
    File('${temp.path}/lib/entity.dart').writeAsStringSync(entitySource);
    if (staleGeneratedFile) {
      File(
        '${temp.path}/lib/entity.zorphy.dart',
      ).writeAsStringSync('// stale generated part, older than the source\n');
    }
    return ProjectValidator(projectDir: temp.path)
        .validate()
        .findings
        .where((f) => f.message.contains('Missing part directive'))
        .toList();
  }

  test('missing part directive WITH a stale generated file is an error', () {
    // Regression: the old `!hasZorphyPart && !hasZorphyFile` guard treated a
    // present stale .zorphy.dart as satisfying the check and reported PASS.
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Entity {
  String get id;
}
''';
    final findings = partFindings(
      entitySource: source,
      staleGeneratedFile: true,
    );
    expect(
      findings,
      isNotEmpty,
      reason:
          'a missing part directive must be an error even when a stale '
          '.zorphy.dart exists on disk',
    );
    expect(findings.first.severity, ValidationSeverity.error);
    expect(findings.first.message, contains("'entity.zorphy.dart'"));
  });

  test('missing part directive and no generated file is still an error', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Entity {
  String get id;
}
''';
    final findings = partFindings(
      entitySource: source,
      staleGeneratedFile: false,
    );
    expect(findings, isNotEmpty);
    expect(findings.first.severity, ValidationSeverity.error);
  });

  test('a correct part directive produces no part-directive finding', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'entity.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Entity {
  String get id;
}
''';
    final findings = partFindings(
      entitySource: source,
      staleGeneratedFile: true,
    );
    expect(findings, isEmpty);
  });
}
