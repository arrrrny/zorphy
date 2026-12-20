import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/inspect_commands.dart';

/// Runs [command] and captures what it writes to its injected output sink.
Future<(int?, String)> _run(
  Command<int> Function(StringSink output) command,
  List<String> args,
) async {
  final buffer = StringBuffer();
  final runner = CommandRunner<int>('zorphy_cli', '')
    ..addCommand(command(buffer));
  final code = await runner.run(args);
  return (code, buffer.toString());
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
      final (code, output) = await _run((out) => ListCommand(output: out), [
        'list',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      expect(output, contains('Zorphy v3 declarations in ${tmp.path}'));
      expect(output, contains('Person'));
      expect(output, contains('@ZorphyEntity()'));
    });

    test('a missing directory is reported, not failed', () async {
      final (code, output) = await _run((out) => ListCommand(output: out), [
        'list',
        '--output',
        '${tmp.path}/missing',
      ]);
      expect(code, 0);
      expect(output, contains('No entities found'));
    });
  });

  group('ValidateCommand', () {
    test('a missing directory is a runtime failure (exit 1)', () async {
      final (code, _) = await _run((out) => ValidateCommand(output: out), [
        'validate',
        '--dir',
        '${tmp.path}/missing',
      ]);
      expect(code, 1);
    });

    test('--json reports a missing directory as structured JSON', () async {
      final (code, output) = await _run((out) => ValidateCommand(output: out), [
        'validate',
        '--dir',
        '${tmp.path}/missing',
        '--json',
      ]);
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
      final (code, _) = await _run((out) => ValidateCommand(output: out), [
        'validate',
        '--dir',
        tmp.path,
      ]);
      expect(code, 1);
    });
  });

  group('DoctorCommand', () {
    test('a missing directory is a runtime failure (exit 1)', () async {
      final (code, _) = await _run((out) => DoctorCommand(output: out), [
        'doctor',
        '--dir',
        '${tmp.path}/missing',
      ]);
      expect(code, 1);
    });

    test('--json reports a missing directory as structured JSON', () async {
      final (code, output) = await _run((out) => DoctorCommand(output: out), [
        'doctor',
        '--dir',
        '${tmp.path}/missing',
        '--json',
      ]);
      expect(code, 1);
      expect(output, contains('"health": "unhealthy"'));
    });
  });
}
