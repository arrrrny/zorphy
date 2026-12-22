import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/inspect_commands.dart';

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
}
