// Paired test for
// zorphy/lib/src/cli/services/project_validator/checks_indexes_helpers.dart:
// index annotation parsing (symbols and @ZorphyIndex.path) and nested getter
// path validation.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

const _pubspec = '''
name: index_helper_probe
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
    temp = Directory.systemTemp.createTempSync('zorphy_idx_helper_');
    File('${temp.path}/pubspec.yaml').writeAsStringSync(_pubspec);
    Directory('${temp.path}/lib').createSync();
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  List<ValidationFinding> indexFindings(String content) {
    File('${temp.path}/lib/entity.dart').writeAsStringSync(content);
    return ProjectValidator(projectDir: temp.path)
        .validate()
        .findings
        .where((f) => f.message.contains('ZORPHY_E007'))
        .toList();
  }

  test('symbol components and path components are both read', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$PriceCurrent {
  int get observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#id)
@ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent get current;
}
''';
    expect(indexFindings(source), isEmpty);
  });

  test('a non-@ZorphyValue container is rejected in a nested path', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class PlainContainer {
  final int observedAtMillis;
  const PlainContainer(this.observedAtMillis);
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  PlainContainer get current;
}
''';
    final findings = indexFindings(source);
    expect(findings, hasLength(1));
    expect(findings.single.message, contains('not a @ZorphyValue type'));
  });

  test('a non-literal path entry reports E007', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

const nested = 'current.observedAtMillis';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path([nested])
abstract class \$PriceSnapshot {
  String get id;
}
''';
    expect(
      indexFindings(source).single.message,
      contains('empty path segment'),
    );
  });

  group('surviving mutants', () {
    // L34 (and/geq) and L104 (eq) are in checks_indexes_helpers.dart.
    // L34's `parts.length >= 2 && parts.last == 'path'` and the `>= 2` are
    // equivalent on every spelling the validator validly indexes (the 1-part
    // `ZorphyIndex` and the 2-part `ZorphyIndex.path`); the qualified forms
    // the helper's comment advertises are not produced as valid indexes by the
    // validator (an aliased `@z.ZorphyIndex.path` is reported as an EMPTY index
    // on correct code), so no valid fixture distinguishes them — same status
    // as #1308's L318 (equivalent-on-valid-input, documented not excluded).
    // L104: the `v.name.lexeme == member` field lookup must match a FIELD,
    // not just a getter.
    test('an index through a FIELD (not getter) on a ZorphyValue resolves (L104)',
        () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$PriceCurrent {
  int observedAtMillis; // a field, not a getter
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent get current;
}
''';
      // correct: _memberTypeName finds the field (== member) and resolves it.
      // the != mutant skips the field and reports "declares no getter".
      expect(indexFindings(source), isEmpty);
    });
  });
}
