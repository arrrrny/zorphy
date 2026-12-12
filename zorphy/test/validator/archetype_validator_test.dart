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
        diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_DOLLAR_PREFIX'),
        isTrue,
      );
      final diagnostic = diagnostics.firstWhere(
        (d) => d.code == 'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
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
        diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_DOLLAR_PREFIX'),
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
        diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_PART_DIRECTIVE'),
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
        diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_PART_DIRECTIVE'),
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
        diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_PART_DIRECTIVE'),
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
          diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_PART_DIRECTIVE'),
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

@ZorphyIntent(replaySafe: true)
class $Charge {
  DateTime get chargedAt;
}
''',
            filePath: 'nodes.dart',
          );

          expect(diagnostics.any((d) => d.code == 'ZORPHY_E004'), isTrue);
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

          expect(diagnostics.any((d) => d.code == 'ZORPHY_E004'), isTrue);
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

        expect(diagnostics.any((d) => d.code == 'ZORPHY_E004'), isFalse);
      });

      test('flags every variable of a multi-variable field declaration', () {
        const validator = ZorphyArchetypeValidator();
        final diagnostics = validator.validateSource(
          _annotationImport +
              r'''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true)
class $Charge {
  DateTime first, second;
}
''',
          filePath: 'nodes.dart',
        );

        final e004 = diagnostics.where((d) => d.code == 'ZORPHY_E004').toList();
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
        diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_REPLAY_SAFE'),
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
        diagnostics.any((d) => d.code == 'ZORPHY_L0_MISSING_REPLAY_SAFE'),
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
}
