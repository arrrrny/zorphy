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

  List<ValidationFinding> w001Findings(String content) {
    File('${temp.path}/lib/entity.dart').writeAsStringSync(content);
    return ProjectValidator(projectDir: temp.path)
        .validate()
        .findings
        .where((f) => f.message.contains('ZORPHY_W001'))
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

  test('a qualified non-path index is read as a symbol index, not a path', () {
    // `z.ZorphyIndex` has two parts whose last is not `path`: the `&&` must be
    // false, so the `||` mutant would misclassify it as a path and report an
    // empty segment for the `#id` symbol argument.
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

@ZorphyEntity(principalKey: #id)
@z.ZorphyIndex(#id)
abstract class \$Thing {
  String get id;
}
''';
    expect(indexFindings(source), isEmpty);
  });

  test('a two-part path is treated as a path', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$Stamp {
  int get seq;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['item.seq'])
abstract class \$Item {
  String get id;
  \$Stamp get item;
}
''';
    expect(indexFindings(source), isEmpty);
  });

  test('a nested path through a field to a non-Value is rejected', () {
    // Exercises the field-name lookup in the nested-path walk: if the field
    // match failed, the "not a @ZorphyValue" error would be suppressed.
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class PlainContainer {
  final int seq;
  const PlainContainer(this.seq);
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['container.seq'])
abstract class \$Holder {
  String get id;
  PlainContainer get container;
}
''';
    final findings = indexFindings(source);
    expect(findings, hasLength(1));
    expect(findings.single.message, contains('not a @ZorphyValue type'));
  });

  test('a qualified non-path index is not read as a path', () {
    // `@x.y.ZorroIndex(#id)` is a qualified non-path index: its full annotation
    // source spells `x.y.ZorroIndex` (no `.path`), so it is read as a symbol
    // index, not a path, and emits no E007. (#1453: the type is read from the
    // full annotation source, so the 3-segment name resolves to `ZorroIndex`
    // instead of being mis-skipped as `y`.) The `&&`→`||` mutant does not
    // change that outcome here — recorded honestly, matching the PR body's status.
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@x.y.ZorphyIndex(#id)
abstract class \$Thing {
  String get id;
}
''';
    expect(indexFindings(source), isEmpty);
  });

  test('a three-part path resolves at the >=3 boundary (not == 2)', () {
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$Stamp {
  int get seq;
}

@ZorphyEntity(principalKey: #id)
@x.y.ZorphyIndex.path(['item.seq'])
abstract class \$Item {
  String get id;
  \$Stamp get item;
}
''';
    expect(indexFindings(source), isEmpty);
  });

  test('a nested path through a middle field to a non-Value is rejected', () {
    // Three segments: the MIDDLE field `container` is looked up via the field
    // name match; if that match failed the "not a @ZorphyValue" error would be
    // suppressed and the path would silently pass.
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class Plain {
  final int seq;
  const Plain(this.seq);
}

@ZorphyValue()
abstract class \$A {
  \$Plain container;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['a.container.seq'])
abstract class \$Root {
  String get id;
  \$A get a;
}
''';
    final findings = indexFindings(source);
    expect(findings, hasLength(1));
    expect(findings.single.message, contains('not a @ZorphyValue type'));
  });

  test('a qualified non-path index with a symbol argument is not read as a path', () {
    // `@x.y.ZorphyIndex(#a)` (non-path, 3-segment qualified) is not read as a
    // path and emits no E007: `#a` is a declared field, and a non-Value target
    // is fine for a symbol index (unlike a path, which would reject it). The
    // `&&`→`||` mutant does not change that outcome here (no E007 either way),
    // so it is NOT killed by this test — recorded honestly, PR body status.
    // The annotation is spelled `ZorphyIndex` so the qualified form is actually
    // read (finding on #1453: the old `ZorroIndex` typo was silently skipped).
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class NotAValue {
  final int b;
  const NotAValue(this.b);
}

@ZorphyEntity(principalKey: #id)
@x.y.ZorphyIndex(#a)
abstract class \$Root {
  String get id;
  NotAValue get a;
}
''';
    expect(indexFindings(source), isEmpty);
  });

  test('a qualified index naming an undeclared symbol reports E007 (finding on #1453)', () {
    // Control: the qualified form is really read, so an undeclared symbol must
    // surface as E007 instead of passing silently.
    const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@x.y.ZorphyIndex(#missing)
abstract class \$Root {
  String get id;
}
''';
    final findings = indexFindings(source);
    expect(findings, hasLength(1));
    expect(findings.single.message, contains('ZORPHY_E007'));
  });

  group('surviving mutants', () {
    // L34 (and/geq) is in checks_indexes_helpers.dart. L34's
    // `parts.length >= 2 && parts.last == 'path'` and the `>= 2` are equivalent
    // on the unqualified spellings the validator validly indexes (`ZorphyIndex`
    // and `ZorphyIndex.path`). Qualified/aliased forms (`@x.y.ZorroIndex`,
    // `@z.ZorroIndex.path`) now resolve their type from the FULL annotation
    // source (#1453 fix), so an aliased prefixed path is correctly recognized
    // and covered by the prefixed regression group above instead of being
    // mis-reported as an empty index; no fixture isolates the L34 mutant alone.
    // L104: the `v.name.lexeme == member` field lookup must match a FIELD,
    // not just a getter.
    test(
      'an index through a FIELD (not getter) on a ZorphyValue resolves (L104)',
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
      },
    );

    test('an index on a non-entity class is ignored (L17)', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyIndex(#missing)
abstract class \$Thing {
  String get id;
}
''';
      expect(indexFindings(source), isEmpty);
    });

    test(
      'a qualified non-path index with an unknown field still reports E007',
      () {
        // `z.ZorphyIndex` has two parts whose last is not `path`: the `&&` must
        // hold so it is read as a symbol index, not skipped as a path.
        const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
@z.ZorphyIndex(#missing)
abstract class \$Thing {
  String get id;
}
''';
        final findings = indexFindings(source);
        expect(findings, hasLength(1));
        expect(
          findings.single.message,
          contains('declares no field "missing"'),
        );
      },
    );

    test('a qualified path index resolves like the unqualified one', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

@ZorphyValue()
abstract class \$PriceCurrent {
  int observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@z.ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent get current;
}
''';
      expect(indexFindings(source), isEmpty);
    });

    test('an equals query through <Entity>Fields.<field> warns (L173)', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Thing {
  String get id;
  int get price;
  bool byFields(Object o) => ThingFields.price.equals(o);
}
''';
      final warnings = w001Findings(source);
      expect(warnings.any((f) => f.message.contains('"price"')), isTrue);
    });

    test('an equals query through <Entity>Fields.<x>.<field> warns (L179)', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Thing {
  String get id;
  int get price;
  bool byPath(Object o) => ThingFields.outer.price.equals(o);
}
''';
      final warnings = w001Findings(source);
      expect(warnings.any((f) => f.message.contains('"price"')), isTrue);
    });

    test(
      'a principal-key field compared with equals is covered (L136/L140)',
      () {
        const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Thing {
  String get id;
  bool sameId(Object o) => id.equals(o);
}
''';
        final warnings = w001Findings(source);
        expect(warnings.any((f) => f.message.contains('"id"')), isFalse);
      },
    );

    test('a field-declaration name is not a local shadow (L220)', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Thing {
  String get id;
  final String tag = 'x';
  bool sameTag(Object o) => tag.equals(o);
}
''';
      final warnings = w001Findings(source);
      expect(warnings.any((f) => f.message.contains('"tag"')), isTrue);
    });

    test('a local variable shadows an entity field in an equals query', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Thing {
  String get id;
  int get price;
  bool check(Object o) {
    final price = 2;
    return price.equals(o);
  }
}
''';
      final warnings = w001Findings(source);
      expect(warnings.any((f) => f.message.contains('"price"')), isFalse);
    });

    test('a top-level variable is not a local shadow (L221)', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

const String tag = 'top';

@ZorphyEntity(principalKey: #id)
abstract class \$Thing {
  String get id;
  String get tag;
  bool sameTag(Object o) => tag.equals(o);
}
''';
      final warnings = w001Findings(source);
      expect(warnings.any((f) => f.message.contains('"tag"')), isTrue);
    });
  });

  group('prefixed two-part @ZorphyIndex.path (issue #1453 exact scenario)', () {
    test('a 2-part prefixed path with a valid target reports no E007', () {
      // The issue's exact false-positive: `@z.ZorphyIndex.path(["a.b"])` was
      // reported E007 because the prefixed path form was not recognized.
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

@ZorphyValue()
abstract class \$B {
  int get b;
}

@ZorphyEntity(principalKey: #id)
@z.ZorphyIndex.path(["a.b"])
abstract class \$A {
  String get id;
  \$B get a;
}
''';
      expect(indexFindings(source), isEmpty);
    });

    test(
      'a 2-part prefixed path with an undeclared component still reports E007',
      () {
        const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart' as z;

@ZorphyValue()
abstract class \$B {
  int get b;
}

@ZorphyEntity(principalKey: #id)
@z.ZorphyIndex.path(['a.missing'])
abstract class \$A {
  String get id;
  \$B get a;
}
''';
        final findings = indexFindings(source);
        expect(findings, hasLength(1));
        expect(findings.single.message, contains('E007'));
      },
    );
  });
}
