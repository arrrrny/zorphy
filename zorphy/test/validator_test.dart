import 'package:test/test.dart';
import 'package:zorphy/validator.dart';

/// A minimal archetype source: `$Nodes` with a matching part directive.
String _archetypeSource({
  String className = r'$Nodes',
  String annotation = '@ZorphyEntity(principalKey: #id)',
  String members = '  String get id;',
  String part = "part 'nodes.zorphy.dart';",
}) =>
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
    '$part\n\n'
    '$annotation\n'
    'abstract class $className {\n'
    '$members\n'
    '}\n';

void main() {
  const validator = ZorphyArchetypeValidator();

  group('ZorphyDiagnostic', () {
    const diagnostic = ZorphyDiagnostic(
      code: ZorphyDiagnosticCode.e004FieldNotEncodable,
      severity: ZorphyDiagnosticSeverity.error,
      message: 'bad type',
      fixHint: 'change it',
      filePath: 'lib/nodes.dart',
      line: 5,
      column: 3,
    );

    test('render includes the file path, position and fix hint', () {
      expect(
        diagnostic.render(),
        'ZORPHY_E004 [error] lib/nodes.dart:5:3 — bad type (fix: change it)',
      );
    });

    test('render omits the path separator when no file path is set', () {
      const noPath = ZorphyDiagnostic(
        code: ZorphyDiagnosticCode.l0MissingDollarPrefix,
        severity: ZorphyDiagnosticSeverity.warning,
        message: 'm',
        fixHint: 'f',
        line: 1,
        column: 2,
      );
      expect(
        noPath.render(),
        'ZORPHY_L0_MISSING_DOLLAR_PREFIX [warning] 1:2 — m (fix: f)',
      );
    });

    test('toString is render', () {
      expect(diagnostic.toString(), diagnostic.render());
    });
  });

  group('validateSource', () {
    test('a clean archetype file has no diagnostics', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a file with no archetype has no diagnostics', () {
      final diagnostics = validator.validateSource(
        'class Plain {\n  int x = 0;\n}\n',
        filePath: 'lib/plain.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('non-class declarations are ignored', () {
      final diagnostics = validator.validateSource(
        'void f() {}\nenum E { a }\n',
        filePath: 'lib/x.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a class without an archetype annotation is ignored', () {
      final diagnostics = validator.validateSource(
        '@Deprecated("x")\nclass Nodes {}\n',
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a class name without the \$ prefix reports L0-001 at the name', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(className: 'Nodes'),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, hasLength(1));
      final d = diagnostics.single;
      expect(d.codeName, 'ZORPHY_L0_MISSING_DOLLAR_PREFIX');
      expect(d.severity, ZorphyDiagnosticSeverity.error);
      expect(d.message, contains('"Nodes"'));
      expect(d.fixHint, r'rename the class to $Nodes');
      expect(d.filePath, 'lib/nodes.dart');
      expect(d.line, 5);
      expect(d.column, 16);
    });

    test('every archetype annotation is recognized', () {
      for (final annotation in [
        '@ZorphyEntity(principalKey: #id)',
        '@ZorphyState()',
        '@ZorphyUnion()',
        '@ZorphyValue()',
        '@ZorphyIntent(replaySafe: true)',
      ]) {
        final diagnostics = validator.validateSource(
          _archetypeSource(annotation: annotation),
          filePath: 'lib/nodes.dart',
        );
        expect(diagnostics, isEmpty, reason: annotation);
      }
    });

    test('a missing part directive is reported', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: ''),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, hasLength(1));
      final d = diagnostics.single;
      expect(d.codeName, 'ZORPHY_L0_MISSING_PART_DIRECTIVE');
      expect(d.message, contains("'nodes.zorphy.dart'"));
      expect(d.fixHint, contains("part 'nodes.zorphy.dart';"));
    });

    test('a mismatched part directive does not satisfy the check', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: "part 'other.zorphy.dart';"),
        filePath: 'lib/nodes.dart',
      );
      expect(
        diagnostics.map((d) => d.codeName),
        contains('ZORPHY_L0_MISSING_PART_DIRECTIVE'),
      );
    });

    test('the expected part name is the file basename', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: "part 'widget.zorphy.dart';"),
        filePath: 'lib/src/widget.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a part directive with a leading ./ prefix is accepted (#1568)', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: "part './nodes.zorphy.dart';"),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a Windows filePath resolves its basename (#1568)', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: "part 'nodes.zorphy.dart';"),
        filePath: r'C:\proj\lib\nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a part URI with a Windows separator is accepted (#1568)', () {
      // The source carries an escaped backslash so the parsed URI value holds
      // one; the validator must unify separators before comparing.
      final diagnostics = validator.validateSource(
        _archetypeSource(part: r"part '.\\nodes.zorphy.dart';"),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a filePath without extension keeps the whole basename', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: "part 'nodes.zorphy.dart';"),
        filePath: 'lib/nodes',
      );
      expect(diagnostics, isEmpty);
    });

    test('an empty filePath skips the part check', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: ''),
        filePath: '',
      );
      expect(diagnostics, isEmpty);
    });

    test('a filePath ending in a slash skips the part check', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: ''),
        filePath: 'lib/',
      );
      expect(diagnostics, isEmpty);
    });

    test('requirePartDirective with a null filePath throws', () {
      expect(
        () => validator.validateSource(_archetypeSource()),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('part-directive'),
          ),
        ),
      );
    });

    test('a basename that starts with a dot keeps its whole name', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: "part '.dart.zorphy.dart';"),
        filePath: 'lib/.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('requirePartDirective false validates in memory', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: ''),
        requirePartDirective: false,
      );
      expect(diagnostics, isEmpty);
    });

    test('the part diagnostic points at the first directive', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(part: ''),
        filePath: 'lib/nodes.dart',
      );
      final d = diagnostics.single;
      expect(d.line, 1);
      expect(d.column, 1);
    });
  });

  group('@ZorphyIntent', () {
    test('a missing replaySafe argument is reported', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(annotation: '@ZorphyIntent()'),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, hasLength(1));
      final d = diagnostics.single;
      expect(d.codeName, 'ZORPHY_L0_MISSING_REPLAY_SAFE');
      expect(d.message, contains(r'$Nodes'));
      expect(d.fixHint, contains('replaySafe'));
    });

    test('replaySafe: false is accepted', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(annotation: '@ZorphyIntent(replaySafe: false)'),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a positional argument does not satisfy replaySafe', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(annotation: '@ZorphyIntent(true)'),
        filePath: 'lib/nodes.dart',
      );
      expect(
        diagnostics.map((d) => d.codeName),
        contains('ZORPHY_L0_MISSING_REPLAY_SAFE'),
      );
    });

    test('a non-canonical field type reports E004', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members: '  Payload when;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, hasLength(1));
      final d = diagnostics.single;
      expect(d.codeName, 'ZORPHY_E004');
      expect(d.message, contains('"when"'));
      expect(d.message, contains('"Payload"'));
      expect(d.fixHint, contains('canonical JSON type'));
    });

    test('canonical field types are accepted', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members:
              '  String a = "";\n'
              '  int b = 0;\n'
              '  num c = 0;\n'
              '  bool d = false;\n'
              '  Map<String, Object?> e = {};\n'
              '  List<String> f = [];\n'
              '  DateTime g = DateTime.utc(2020);\n'
              '  Map<Object, Object?> h = {};\n'
              '  List<Object?> i = [];\n'
              '  Duration j = Duration.zero;\n'
              '  Uri k = Uri();',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('every variable of a multi-variable field is checked', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members: '  Payload a, b;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, hasLength(2));
      expect(diagnostics.map((d) => d.codeName), everyElement('ZORPHY_E004'));
      expect(diagnostics[0].message, contains('"a"'));
      expect(diagnostics[1].message, contains('"b"'));
    });

    test('an untyped field is skipped', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members: '  var x = 1;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a non-canonical getter return type reports E004', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members: '  Payload get when;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.message, contains('"when"'));
    });

    test('a getter without a return type is skipped', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members: '  get when => null;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('non-field members are ignored', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members: '  void run(DateTime when) {}',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a non-intent archetype does not check fields', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          members: '  String get id;\n  DateTime when = DateTime(2020);',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('diagnostics are reported in source order', () {
      final diagnostics = validator.validateSource(
        'import \'package:zorphy_annotation/zorphy_annotation.dart\';\n'
        '@ZorphyIntent()\n'
        'abstract class Nodes {\n'
        '  Payload when;\n'
        '}\n',
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics.map((d) => d.codeName), [
        'ZORPHY_L0_MISSING_DOLLAR_PREFIX',
        'ZORPHY_L0_MISSING_REPLAY_SAFE',
        'ZORPHY_E004',
        'ZORPHY_L0_MISSING_PART_DIRECTIVE',
      ]);
    });
  });

  group('principalKey and static-member rules (issue #1453)', () {
    test('a @ZorphyEntity root without principalKey reports E001', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(annotation: '@ZorphyEntity()'),
        filePath: 'lib/nodes.dart',
      );
      final e001 = diagnostics.where((d) => d.codeName == 'ZORPHY_E001');
      expect(e001, hasLength(1));
      expect(
        e001.single.message,
        contains('missing the required "principalKey"'),
      );
    });

    test('a valid principalKey root is clean', () {
      // default: @ZorphyEntity(principalKey: #id) with a non-nullable String id getter
      final diagnostics = validator.validateSource(
        _archetypeSource(),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a nullable principalKey field reports E001', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyEntity(principalKey: #id)',
          members: '  String? get id;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(
        diagnostics.where((d) => d.codeName == 'ZORPHY_E001'),
        hasLength(1),
      );
    });

    test('a non-String/int principalKey field reports E001', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyEntity(principalKey: #id)',
          members: '  bool get id;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(
        diagnostics.where((d) => d.codeName == 'ZORPHY_E001'),
        hasLength(1),
      );
    });

    test('a composite principalKey of valid fields is clean', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyEntity(principalKey: [#a, #b])',
          members: '  String get a;\n  String get b;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a static non-canonical member on an intent is skipped (no E004)', () {
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyIntent(replaySafe: true)',
          members: '  static const Object bad = null;\n  String get ok;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a prefixed @z.ZorphyIntent is still validated (not skipped)', () {
      final diagnostics = validator.validateSource(
        "import 'package:zorphy_annotation/zorphy_annotation.dart' as z;\n"
        "part 'nodes.zorphy.dart';\n"
        '@z.ZorphyIntent(replaySafe: true)\n'
        'abstract class \$Nodes {\n'
        '  Payload get bad;\n'
        '}\n',
        filePath: 'lib/nodes.dart',
      );
      expect(
        diagnostics.where((d) => d.codeName == 'ZORPHY_E004'),
        hasLength(1),
      );
    });
  });

  group('principalKey root/subtype parity and deferral (finding on #1453)', () {
    test('a subtype that implements a root does not report E001 (finding on #1453)', () {
      // $OrderNotification implements $Notification and inherits the key; the
      // validator must not demand a local principalKey on the subtype.
      final diagnostics = validator.validateSource(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n"
        '@ZorphyEntity(principalKey: #id)\n'
        'abstract class \$Notification {\n'
        '  String get id;\n'
        '}\n'
        '@ZorphyEntity\n'
        'abstract class \$OrderNotification implements \$Notification {\n'
        '}\n',
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics.where((d) => d.codeName == 'ZORPHY_E001'), isEmpty);
    });

    test('a composite principalKey with a nullable component is clean (finding on #1453)', () {
      // Resolver parity: a composite key may have nullable components; only a
      // scalar key must be non-nullable.
      final diagnostics = validator.validateSource(
        _archetypeSource(
          annotation: '@ZorphyEntity(principalKey: [#sellerId, #sku])',
          members: '  String get sellerId;\n  String? get sku;',
        ),
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics, isEmpty);
    });

    test('a constant-reference principalKey defers to the resolver (finding on #1453)', () {
      // `const entityKey = #id;` — Layer 0 cannot evaluate the identifier, so it
      // defers instead of reporting E001.
      final diagnostics = validator.validateSource(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n"
        'const entityKey = #id;\n'
        '@ZorphyEntity(principalKey: entityKey)\n'
        'abstract class \$Nodes {\n'
        '  String get id;\n'
        '}\n',
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics.where((d) => d.codeName == 'ZORPHY_E001'), isEmpty);
    });

    test('an inferred-typed principalKey member defers (finding on #1453)', () {
      // `final id = 'x';` has an inferred type; the member EXISTS so it must not
      // be reported as "names no field", and the type is the resolver's job.
      final diagnostics = validator.validateSource(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        "part 'nodes.zorphy.dart';\n"
        '@ZorphyEntity(principalKey: #id)\n'
        'abstract class \$Nodes {\n'
        "  final id = 'x';\n"
        '}\n',
        filePath: 'lib/nodes.dart',
      );
      expect(diagnostics.where((d) => d.codeName == 'ZORPHY_E001'), isEmpty);
    });

    test(
      'a scalar nullable principalKey still reports E001 (resolver parity)',
      () {
        // A SCALAR key stays non-nullable even though composite keys allow it.
        final diagnostics = validator.validateSource(
          _archetypeSource(
            annotation: '@ZorphyEntity(principalKey: #id)',
            members: '  String? get id;',
          ),
          filePath: 'lib/nodes.dart',
        );
        expect(
          diagnostics.where((d) => d.codeName == 'ZORPHY_E001'),
          hasLength(1),
        );
      },
    );
  });
}
