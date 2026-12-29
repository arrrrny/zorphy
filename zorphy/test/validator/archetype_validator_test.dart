@Timeout(Duration(minutes: 2))
library;

import 'package:test/test.dart';
import 'package:zorphy/validator.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

void main() {
  group('ZorphyArchetypeValidator — missing \$ prefix', () {
    test('flags an archetype class whose name lacks the \$ prefix', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
class Invoice {
  String get id;
}
''',
        filePath: 'nodes.dart',
      );

      expect(
        diagnostics.any((d) => d.codeName == 'ZORPHY_L0_MISSING_DOLLAR_PREFIX'),
        isTrue,
      );
      final diagnostic = diagnostics.firstWhere(
        (d) => d.codeName == 'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
      );
      expect(diagnostic.severity, ZorphyDiagnosticSeverity.error);
      expect(diagnostic.line, greaterThan(0));
    });

    test('accepts an archetype class whose name carries the \$ prefix', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''',
        filePath: 'nodes.dart',
      );

      expect(
        diagnostics.any((d) => d.codeName == 'ZORPHY_L0_MISSING_DOLLAR_PREFIX'),
        isFalse,
      );
    });
  });

  group('ZorphyArchetypeValidator — missing part directive', () {
    test('flags a file with an archetype but no part directive', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''',
        filePath: 'nodes.dart',
      );

      expect(
        diagnostics.any(
          (d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
        ),
        isTrue,
      );
    });

    test('accepts a file that declares the matching part directive', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''',
        filePath: 'nodes.dart',
      );

      expect(
        diagnostics.any(
          (d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
        ),
        isFalse,
      );
    });

    test('requirePartDirective: false suppresses the part check', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''',
        filePath: 'nodes.dart',
        requirePartDirective: false,
      );

      expect(
        diagnostics.any(
          (d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
        ),
        isFalse,
      );
    });

    test('throws when an archetype is validated without a filePath', () {
      const validator = ZorphyArchetypeValidator();
      expect(
        () => validator.validateSource(
          _annotationImport +
              r'''
@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'requirePartDirective: false allows an archetype without a filePath',
      () {
        const validator = ZorphyArchetypeValidator();
        final diagnostics = validator.validateSource(
          _annotationImport +
              r'''
@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''',
          requirePartDirective: false,
        );

        expect(
          diagnostics.any(
            (d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
          ),
          isFalse,
        );
      },
    );
  });

  group(
    'ZorphyArchetypeValidator — ZORPHY_E004 (intent field not encodable)',
    () {
      test(
        'flags an @ZorphyIntent field whose type has no canonical JSON form',
        () {
          const validator = ZorphyArchetypeValidator();
          final diagnostics = validator.validateSource(
            _annotationImport +
                r'''
part 'nodes.zorphy.dart';

class Payload;

@ZorphyIntent(replaySafe: true)
class $Charge {
  Payload get chargedAt;
}
''',
            filePath: 'nodes.dart',
          );

          expect(diagnostics.any((d) => d.codeName == 'ZORPHY_E004'), isTrue);
        },
      );

      test(
        'flags a dynamic-typed @ZorphyIntent field as non-canonical (#1024)',
        () {
          const validator = ZorphyArchetypeValidator();
          final diagnostics = validator.validateSource(
            _annotationImport +
                r'''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true)
class $Charge {
  dynamic get payload;
}
''',
            filePath: 'nodes.dart',
          );

          expect(diagnostics.any((d) => d.codeName == 'ZORPHY_E004'), isTrue);
        },
      );

      test('accepts an @ZorphyIntent whose fields are all canonical JSON', () {
        const validator = ZorphyArchetypeValidator();
        final diagnostics = validator.validateSource(
          _annotationImport +
              r'''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true)
class $Charge {
  String get id;
  int get amount;
}
''',
          filePath: 'nodes.dart',
        );

        expect(diagnostics.any((d) => d.codeName == 'ZORPHY_E004'), isFalse);
      });

      test('flags every variable of a multi-variable field declaration', () {
        const validator = ZorphyArchetypeValidator();
        final diagnostics = validator.validateSource(
          _annotationImport +
              r'''
part 'nodes.zorphy.dart';

class Payload;

@ZorphyIntent(replaySafe: true)
class $Charge {
  Payload first, second;
}
''',
          filePath: 'nodes.dart',
        );

        final e004 = diagnostics
            .where((d) => d.codeName == 'ZORPHY_E004')
            .toList();
        expect(e004, hasLength(2));
      });
    },
  );

  group('ZorphyArchetypeValidator — missing required replaySafe', () {
    test('flags an @ZorphyIntent without the required replaySafe argument', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'nodes.zorphy.dart';

@ZorphyIntent()
class $Charge {
  String get id;
}
''',
        filePath: 'nodes.dart',
      );

      expect(
        diagnostics.any((d) => d.codeName == 'ZORPHY_L0_MISSING_REPLAY_SAFE'),
        isTrue,
      );
    });

    test('accepts an @ZorphyIntent that passes replaySafe', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: false)
class $Charge {
  String get id;
}
''',
        filePath: 'nodes.dart',
      );

      expect(
        diagnostics.any((d) => d.codeName == 'ZORPHY_L0_MISSING_REPLAY_SAFE'),
        isFalse,
      );
    });
  });

  group('ZorphyArchetypeValidator — clean source', () {
    test('a fully valid archetype source yields no diagnostics', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''',
        filePath: 'nodes.dart',
      );

      expect(diagnostics, isEmpty);
    });

    test('a source with no archetype yields no diagnostics', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(r'''
void main() {
  print('hello');
}
''', filePath: 'plain.dart');

      expect(diagnostics, isEmpty);
    });
  });

  group('ZorphyArchetypeValidator — path and diagnostic edges', () {
    const archetype = r'''
@ZorphyEntity(principalKey: #id)
class $Invoice {
  String get id;
}
''';

    test('the expected part name is the file basename plus .zorphy.dart', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport + archetype,
        filePath: '/tmp/dir/user.dart',
      );
      final part = diagnostics.firstWhere(
        (d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
      );
      expect(part.message, contains("'user.zorphy.dart'"));
    });

    test('a path with no extension uses the whole basename', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport + archetype,
        filePath: '/tmp/dir/user',
      );
      expect(
        diagnostics.any(
          (d) =>
              d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE' &&
              d.message.contains("'user.zorphy.dart'"),
        ),
        isTrue,
      );
    });

    test('a directory-only path skips the part check', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport + archetype,
        filePath: '/tmp/dir/',
      );
      expect(
        diagnostics.any(
          (d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
        ),
        isFalse,
      );
    });

    test('an empty path skips the part check', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport + archetype,
        filePath: '',
      );
      expect(
        diagnostics.any(
          (d) => d.codeName == 'ZORPHY_L0_MISSING_PART_DIRECTIVE',
        ),
        isFalse,
      );
    });

    test('an intent getter with a non-canonical type is flagged', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'go.zorphy.dart';
class Payload;
@ZorphyIntent(replaySafe: true)
class $Go {
  Payload get when;
}
''',
        filePath: 'go.dart',
      );
      final e004 = diagnostics.firstWhere((d) => d.codeName == 'ZORPHY_E004');
      expect(e004.message, contains('"when"'));
      expect(e004.message, contains('Payload'));
    });

    test('a field declaration with no type is skipped', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'go.zorphy.dart';
@ZorphyIntent(replaySafe: true)
class $Go {
  var x = 1;
}
''',
        filePath: 'go.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('render includes the file path when known and omits it otherwise', () {
      const withPath = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e004FieldNotEncodable,
        severity: ZorphyDiagnosticSeverity.error,
        message: 'm',
        fixHint: 'f',
        filePath: 'a.dart',
        line: 2,
        column: 3,
      );
      expect(withPath.render(), 'ZORPHY_E004 [error] a.dart:2:3 — m (fix: f)');
      expect(withPath.toString(), withPath.render());
      const withoutPath = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.e002MixedArchetypes,
        severity: ZorphyDiagnosticSeverity.warning,
        message: 'm',
        fixHint: 'f',
        line: 1,
        column: 1,
      );
      expect(withoutPath.render(), 'ZORPHY_E002 [warning] 1:1 — m (fix: f)');
    });
  });

  group('ZorphyArchetypeValidator — #1435 Uri/Duration admitted', () {
    test(
      'accepts @ZorphyIntent fields typed Uri, Uri?, Duration, Duration?, '
      'List<Uri> and Map<String, Duration> with zero ZORPHY_E004 (#1435)',
      () {
        const validator = ZorphyArchetypeValidator();
        final diagnostics = validator.validateSource(
          _annotationImport +
              r'''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true)
class $Charge {
  Uri get homepage;
  Uri? maybeUri;
  Duration get timeout;
  Duration? maybeDuration;
  List<Uri> endpoints;
  Map<String, Duration> limits;
}
''',
          filePath: 'nodes.dart',
        );

        expect(diagnostics.any((d) => d.codeName == 'ZORPHY_E004'), isFalse);
      },
    );

    test('negative control: a dynamic-typed field still emits ZORPHY_E004', () {
      const validator = ZorphyArchetypeValidator();
      final diagnostics = validator.validateSource(
        _annotationImport +
            r'''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true)
class $Charge {
  dynamic get payload;
}
''',
        filePath: 'nodes.dart',
      );

      expect(diagnostics.any((d) => d.codeName == 'ZORPHY_E004'), isTrue);
    });

    test(
      'negative control: a raw @ZorroEntity field still emits ZORPHY_E004',
      () {
        const validator = ZorphyArchetypeValidator();
        final diagnostics = validator.validateSource(
          _annotationImport +
              r'''
part 'nodes.zorphy.dart';

@ZorroEntity(principalKey: #id)
class $LineItem {
  String get id;
}

@ZorphyIntent(replaySafe: true)
class $Order {
  $LineItem get lineItem;
}
''',
          filePath: 'nodes.dart',
        );

        expect(diagnostics.any((d) => d.codeName == 'ZORPHY_E004'), isTrue);
      },
    );
  });
}
