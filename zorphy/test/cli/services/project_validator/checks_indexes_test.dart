// Paired test for
// zorphy/lib/src/cli/services/project_validator/checks_indexes.dart:
// ZORPHY_E007 / W001 validation including @ZorphyIndex.path nested getters.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

const _pubspec = '''
name: index_probe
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
    temp = Directory.systemTemp.createTempSync('zorphy_idx_pair_');
    File('${temp.path}/pubspec.yaml').writeAsStringSync(_pubspec);
    Directory('${temp.path}/lib').createSync();
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  List<ValidationFinding> validate(String content) {
    File('${temp.path}/lib/entity.dart').writeAsStringSync(content);
    return ProjectValidator(projectDir: temp.path)
        .validate()
        .findings
        .where((f) => f.message.contains('ZORPHY_E007'))
        .toList();
  }

  test('a valid nested @ZorphyValue getter path has no E007', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$PriceCurrent {
  int get observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent get current;
}
''';
    expect(validate(source), isEmpty);
  });

  test('an unknown leaf getter in a nested path reports E007', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$PriceCurrent {
  int get observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.missing'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent get current;
}
''';
    final findings = validate(source);
    expect(findings, hasLength(1));
    expect(findings.single.message, contains('current.missing'));
    expect(findings.single.message, contains('no getter "missing"'));
  });

  test('an empty path segment reports E007', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current..observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
}
''';
    expect(validate(source).single.message, contains('empty path segment'));
  });

  test('an index naming an undeclared component reports the field/getter fix (L153)',
      () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#missing)
abstract class \$Thing {
  String get id;
}
''';
    final findings = validate(source);
    expect(findings, hasLength(1));
    expect(
      findings.single.message,
      contains('add the field/getter'),
      reason: 'the fix text must keep the "/" (the div mutant renders "field*getter")',
    );
  });
}
