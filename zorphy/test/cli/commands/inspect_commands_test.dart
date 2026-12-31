import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/inspect_commands.dart';

/// The zorphy package root, located by upward search rather than a relative
/// `Directory.current.parent` lookup. Under `dart test`, `Platform.script` is
/// a compiled kernel dill, not the source file, so the process CWD (the runner
/// sets it to the package root, and no test mutates it any more) is the
/// primary seed; the script parent is a fallback for direct `dart run`. Both
/// walk up to `pubspec.yaml` + `lib/zorphy.dart`.
Directory _packageRoot() {
  final seeds = <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ];
  for (final seed in seeds) {
    var dir = seed;
    while (true) {
      if (File('${dir.path}/pubspec.yaml').existsSync() &&
          File('${dir.path}/lib/zorphy.dart').existsSync()) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  fail('could not locate the zorphy package root');
}

/// Runs [command] and captures what it writes to its injected output and
/// error sinks.
Future<(int?, String, String)> _run(
  Command<int> Function(StringSink output, StringSink errorOutput) command,
  List<String> args,
) async {
  final buffer = StringBuffer();
  final errorBuffer = StringBuffer();
  final runner = CommandRunner<int>('zorphy_cli', '')
    ..addCommand(command(buffer, errorBuffer));
  final code = await runner.run(args);
  return (code, buffer.toString(), errorBuffer.toString());
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_inspect_cmd_');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  group('ListCommand', () {
    test('defaults to the real stdio sinks and names itself', () {
      final command = ListCommand();
      expect(command.name, 'list');
      expect(command.description, isNotEmpty);
      final validate = ValidateCommand();
      expect(validate.name, 'validate');
      expect(validate.description, isNotEmpty);
      final doctor = DoctorCommand();
      expect(doctor.name, 'doctor');
      expect(doctor.description, isNotEmpty);
      expect(doctor.description, contains('stale/corrupt'));
    });

    test('lists a v3 declaration with its annotation', () async {
      await File('${tmp.path}/person.dart').writeAsString('''
@ZorphyEntity()
abstract class \$Person {}
''');
      final (code, output, _) = await _run(
        (out, err) => ListCommand(output: out, errorOutput: err),
        ['list', '--output', tmp.path],
      );
      expect(code, 0);
      expect(output, contains('Zorphy v3 declarations in ${tmp.path}'));
      expect(output, contains('Person'));
      expect(output, contains('@ZorphyEntity()'));
    });

    test('a missing directory is reported, not failed', () async {
      final (code, output, _) = await _run(
        (out, err) => ListCommand(output: out, errorOutput: err),
        ['list', '--output', '${tmp.path}/missing'],
      );
      expect(code, 0);
      expect(output, contains('No entities found'));
    });

    test('skips generated, non-Dart and non-archetype declarations', () async {
      await File('${tmp.path}/notes.txt').writeAsString('not dart');
      for (final name in ['a.g.dart', 'b.zorphy.dart', 'c.freezed.dart']) {
        await File('${tmp.path}/$name')
            .writeAsString('@ZorphyEntity()\nclass \$Hidden {}\n');
      }
      await File('${tmp.path}/mixed.dart').writeAsString('''
@ZorphyValue()
class \$Kept {}

class Unannotated {}

@deprecated
class NotArchetype {}
''');
      final (code, output, _) = await _run(
        (out, err) => ListCommand(output: out, errorOutput: err),
        ['list', '--output', tmp.path],
      );
      expect(code, 0);
      expect(output, contains('Kept'));
      expect(output, isNot(contains('Hidden')));
      expect(output, isNot(contains('Unannotated')));
      expect(output, isNot(contains('NotArchetype')));
    });

    test('defaults the output directory to lib/src/domain/entities when --output is omitted', () async {
      // Isolate the working directory WITHOUT mutating it: run the real CLI in
      // a child whose cwd is the empty temp dir, so the default relative
      // 'lib/src/domain/entities' resolves there and the process-global CWD is
      // never leaked into concurrent files (the defect this test used to carry).
      final pkgConfig = '${_packageRoot().path}/.dart_tool/package_config.json';
      final binPath = '${_packageRoot().path}/bin/zorphy_cli.dart';
      final result = await Process.run('dart', [
        '--packages=$pkgConfig',
        binPath,
        'list',
      ], workingDirectory: tmp.path);
      expect(result.exitCode, 0);
      expect(
        result.stdout,
        contains(
          'No entities found. Directory does not exist: lib/src/domain/entities',
        ),
      );
    });
  });

  group('ListCommand parity (issue 1458)', () {
    test(
      'lists enums and classes annotated through an import prefix',
      () async {
        File('${tmp.path}/color.dart')
            .writeAsStringSync('enum Color { red, green }\n');
        File('${tmp.path}/prefixed.dart').writeAsStringSync(
          "import 'zorphy_annotation/zorphy_annotation.dart' as z;\n"
          '@z.ZorphyEntity\nclass Prefixed {}\n',
        );
        final (_, output, _) = await _run(
          (out, err) => ListCommand(output: out, errorOutput: err),
          ['list', '--output', tmp.path],
        );
        expect(
          output,
          contains('Color'),
          reason: 'the CLI list must align with MCP and list enums: $output',
        );
        expect(
          output,
          contains('Prefixed'),
          reason:
              'the CLI list must handle a prefixed @z.ZorphyEntity: $output',
        );
      },
    );
  });

  group('ValidateCommand', () {
    test('a missing directory is a runtime failure (exit 1)', () async {
      final (code, _, err) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', '${tmp.path}/missing'],
      );
      expect(code, 1);
      expect(err, contains('Directory not found'));
    });

    test('--json reports a missing directory as structured JSON', () async {
      final (code, output, _) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', '${tmp.path}/missing', '--json'],
      );
      expect(code, 1);
      expect(output, contains('"errorCount": 1'));
      expect(output, contains('Directory not found'));
    });

    test('a project with findings exits 1', () async {
      await File('${tmp.path}/pubspec.yaml').writeAsString('''
name: fixture
dependencies:
  zorphy: any
  zorphy_annotation: any
''');
      final lib = Directory('${tmp.path}/lib')..createSync();
      await File('${lib.path}/entity.dart').writeAsString('''
@ZorphyEntity()
abstract class \$Thing {}
''');
      final (code, _, _) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', tmp.path],
      );
      expect(code, 1);
    });

    test(
      '--json prints the structured findings for an existing project',
      () async {
        await File('${tmp.path}/pubspec.yaml').writeAsString('''
name: fixture
dependencies:
  zorphy: any
  zorphy_annotation: any
dev_dependencies:
  build_runner: any
''');
        final lib = Directory('${tmp.path}/lib')..createSync();
        // A generic entity root is a finding that carries a line number and a
        // fix suggestion, so the JSON printer's optional members are covered.
        await File('${lib.path}/entity.dart').writeAsString('''
@ZorphyEntity()
abstract class \$Box<T> {}
''');
        final (code, output, _) = await _run(
          (out, err) => ValidateCommand(output: out, errorOutput: err),
          ['validate', '--dir', tmp.path, '--json'],
        );
        expect(code, 1);
        final decoded = jsonDecode(output) as Map<String, dynamic>;
        expect(decoded['directory'], tmp.path);
        final findings = (decoded['findings'] as List)
            .cast<Map<String, dynamic>>();
        expect(findings, isNotEmpty);
        for (final finding in findings) {
          expect(finding, contains('message'));
          expect(finding, contains('severity'));
        }
        expect(findings.any((f) => f.containsKey('filePath')), isTrue);
        expect(findings.any((f) => f.containsKey('lineNumber')), isTrue);
        // The `!=` -> `==` mutant at line 169 omits 'lineNumber' for findings
        // that have one and adds it as null for those that do not, so require
        // at least one finding with a genuinely non-null line number.
        expect(findings.any((f) => f['lineNumber'] != null), isTrue);
      },
    );

    test('a clean project exits 0 and prints the text report', () async {
      await File('${tmp.path}/pubspec.yaml').writeAsString('''
name: fixture
dependencies:
  zorphy: any
  zorphy_annotation: any
dev_dependencies:
  build_runner: any
''');
      Directory('${tmp.path}/lib').createSync();
      final (code, output, _) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', tmp.path],
      );
      expect(code, 0);
      expect(output, contains('No issues found'));
    });

    test('--json reports findings with their location and fix', () async {
      await File('${tmp.path}/pubspec.yaml').writeAsString('''
name: fixture
dependencies:
  zorphy: any
  zorphy_annotation: any
''');
      final lib = Directory('${tmp.path}/lib')..createSync();
      await File('${lib.path}/entity.dart').writeAsString('''
@ZorphyEntity()
abstract class \$Thing {}
''');
      final (code, output, _) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', tmp.path, '--json'],
      );
      expect(code, 1);
      expect(output, contains('"findings"'));
      expect(output, contains('"filePath"'));
      expect(output, contains('"fixSuggestion"'));
    });

    test('scans a non-lib --source directory (ValidateCommand)', () async {
      await File('${tmp.path}/pubspec.yaml').writeAsString('''
name: fixture
dependencies:
  zorphy: any
  zorphy_annotation: any
''');
      final lib = Directory('${tmp.path}/lib')..createSync();
      final extra = Directory('${tmp.path}/extra')..createSync();
      await File('${lib.path}/clean.dart').writeAsString('class Clean {}\n');
      // A generic entity root in the extra source: only reported when the
      // --source directory is part of the validator's sourceDirs.
      await File('${extra.path}/bad.dart').writeAsString('''
@ZorphyEntity()
abstract class \$Box<T> {}
''');
      final (code, output, _) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', tmp.path, '--source', extra.path, '--json'],
      );
      expect(code, 1);
      final decoded = jsonDecode(output) as Map<String, dynamic>;
      final findings = (decoded['findings'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        findings.any(
          (f) => (f['filePath'] as String?)?.contains('bad.dart') ?? false,
        ),
        isTrue,
      );
    });
  });

  group('DoctorCommand', () {
    test('a missing directory is a runtime failure (exit 1)', () async {
      final (code, _, err) = await _run(
        (out, err) => DoctorCommand(output: out, errorOutput: err),
        ['doctor', '--dir', '${tmp.path}/missing'],
      );
      expect(code, 1);
      expect(err, contains('Directory not found'));
    });

    test('--json reports a missing directory as structured JSON', () async {
      final (code, output, _) = await _run(
        (out, err) => DoctorCommand(output: out, errorOutput: err),
        ['doctor', '--dir', '${tmp.path}/missing', '--json'],
      );
      expect(code, 1);
      expect(output, contains('"health": "unhealthy"'));
    });

    test('--json reports a dry-run scan of an existing project', () async {
      final lib = Directory('${tmp.path}/lib')..createSync();
      await File('${lib.path}/stale.zorphy.dart').writeAsString('// stale\n');
      final (_, output, _) = await _run(
        (out, err) => DoctorCommand(output: out, errorOutput: err),
        ['doctor', '--dir', tmp.path, '--dry-run', '--json'],
      );
      final decoded = jsonDecode(output) as Map<String, dynamic>;
      expect(decoded['dryRun'], isTrue);
      expect(
        decoded['deletedFiles'] as List,
        contains(endsWith('stale.zorphy.dart')),
      );
    });

    test('a text dry-run report of a healthy project exits 0', () async {
      Directory('${tmp.path}/lib').createSync();
      final (code, output, _) = await _run(
        (out, err) => DoctorCommand(output: out, errorOutput: err),
        ['doctor', '--dir', tmp.path, '--dry-run'],
      );
      expect(code, 0);
      expect(output, contains('Project health'));
    });

    test('a clean project runs the service and reports its verdict', () async {
      final (code, output, _) = await _run(
        (out, err) => DoctorCommand(output: out, errorOutput: err),
        ['doctor', '--dir', tmp.path, '--dry-run'],
      );
      expect(code, 0);
      expect(output, isNotEmpty);
    });

    test('--json reports the service result as JSON', () async {
      final (code, output, _) = await _run(
        (out, err) => DoctorCommand(output: out, errorOutput: err),
        ['doctor', '--dir', tmp.path, '--dry-run', '--json'],
      );
      expect(code, 0);
      expect(output, contains('"health"'));
    });

    test(
      'scans a non-lib --source directory for stale parts (DoctorCommand)',
      () async {
        final lib = Directory('${tmp.path}/lib')..createSync();
        final extra = Directory('${tmp.path}/extra')..createSync();
        await File('${lib.path}/keep.dart').writeAsString('// lib\n');
        await File('${extra.path}/stale.zorphy.dart')
            .writeAsString('// stale\n');
        final (_, output, _) = await _run(
          (out, err) => DoctorCommand(output: out, errorOutput: err),
          [
            'doctor',
            '--dir',
            tmp.path,
            '--source',
            extra.path,
            '--dry-run',
            '--json',
          ],
        );
        final decoded = jsonDecode(output) as Map<String, dynamic>;
        expect(
          (decoded['deletedFiles'] as List).any(
            (f) => f.toString().contains('stale.zorphy.dart'),
          ),
          isTrue,
        );
      },
    );

    test('commands default to the process sinks', () async {
      final (listCode, _, _) = await _run((_, _) => ListCommand(), [
        'list',
        '--output',
        tmp.path,
      ]);
      expect(listCode, 0);

      final (validateCode, _, _) = await _run((_, _) => ValidateCommand(), [
        'validate',
        '--dir',
        tmp.path,
      ]);
      expect(validateCode, 1); // no pubspec.yaml → validation error

      final (doctorCode, _, _) = await _run((_, _) => DoctorCommand(), [
        'doctor',
        '--dir',
        tmp.path,
        '--dry-run',
      ]);
      expect(doctorCode, 0); // nothing to diagnose in an empty project
    });
  });

  group('surviving mutants', () {
    test('validate --json includes a non-null lineNumber for a located finding (L169)', () async {
      await File('${tmp.path}/pubspec.yaml').writeAsString('''
name: fixture
dependencies:
  zorphy: any
  zorphy_annotation: any
''');
      final lib = Directory('${tmp.path}/lib')..createSync();
      // A generic entity root is a located finding (carries a line number).
      await File('${lib.path}/entity.dart')
          .writeAsString('@ZorphyEntity()\nabstract class \$Box<T> {}\n');
      final (_, output, _) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', tmp.path, '--json'],
      );
      final decoded = jsonDecode(output) as Map<String, dynamic>;
      final findings = (decoded['findings'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        findings.any((f) => f['lineNumber'] is int),
        isTrue,
        reason: 'a located finding must serialize a non-null lineNumber (the == null mutant omits it)',
      );
    });

    test('validate scans an extra --source directory beyond lib (L123)', () async {
      await File('${tmp.path}/pubspec.yaml').writeAsString('''
name: fixture
dependencies:
  zorphy: any
  zorphy_annotation: any
''');
      Directory('${tmp.path}/lib').createSync(); // clean lib: no findings there
      final extra = Directory('${tmp.path}/extra')..createSync();
      await File('${extra.path}/entity.dart').writeAsString(
        '@ZorphyEntity()\nabstract class \$Box<T> {}\n', // generic-root finding
      );
      final (_, output, _) = await _run(
        (out, err) => ValidateCommand(output: out, errorOutput: err),
        ['validate', '--dir', tmp.path, '--source', 'extra', '--json'],
      );
      final decoded = jsonDecode(output) as Map<String, dynamic>;
      final findings = (decoded['findings'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        findings.any((f) => (f['filePath'] as String? ?? '').contains('extra')),
        isTrue,
        reason: 'the extra source dir must be scanned; the == lib mutant would skip it and report no such finding',
      );
    });

    test(
      'doctor --dry-run scans an extra --source directory beyond lib (L225)',
      () async {
        Directory('${tmp.path}/lib').createSync();
        final extra = Directory('${tmp.path}/extra')..createSync();
        await File('${extra.path}/stale.zorphy.dart')
            .writeAsString('// stale\n');
        final (_, output, _) = await _run(
          (out, err) => DoctorCommand(output: out, errorOutput: err),
          [
            'doctor',
            '--dir',
            tmp.path,
            '--source',
            'extra',
            '--dry-run',
            '--json',
          ],
        );
        final decoded = jsonDecode(output) as Map<String, dynamic>;
        final deleted = (decoded['deletedFiles'] as List).cast<String>();
        expect(
          deleted.any((f) => f.contains('stale.zorphy.dart')),
          isTrue,
          reason: 'the extra source dir stale file must be found; the == lib mutant would skip it',
        );
      },
    );

    test(
      'list with the default directory scans lib/src/domain/entities (L36)',
      () async {
        final proj = await Directory.systemTemp.createTemp(
          'zorphy_list_default_',
        );
        try {
          await Directory('${proj.path}/lib/src/domain/entities')
              .create(recursive: true);
          await File('${proj.path}/lib/src/domain/entities/person.dart')
              .writeAsString('@ZorphyEntity()\nabstract class \$Person {}\n');
          final pkgConfig =
              '${_packageRoot().path}/.dart_tool/package_config.json';
          final binPath = '${_packageRoot().path}/bin/zorphy_cli.dart';
          // Run the real CLI in a child whose cwd is proj, so the DEFAULT
          // 'lib/src/domain/entities' (relative) resolves there. The / -> * mutants
          // would point at a nonexistent default and find nothing.
          final result = await Process.run('dart', [
            '--packages=$pkgConfig',
            binPath,
            'list',
          ], workingDirectory: proj.path);
          expect(result.exitCode, 0);
          expect(result.stdout, contains('Person'));
        } finally {
          if (proj.existsSync()) await proj.delete(recursive: true);
        }
      },
    );
  });
}
