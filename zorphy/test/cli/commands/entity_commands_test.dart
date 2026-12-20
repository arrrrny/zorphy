import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/entity_commands.dart';
import 'package:zorphy/src/cli/utils/field_parser.dart';

Future<int?> _run(Command<int> command, List<String> args) =>
    (CommandRunner<int>('zorphy_cli', '')..addCommand(command)).run(args);

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_entity_cmd_');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  group('CreateCommand', () {
    test('a record-typed field reaches the entity as one field', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Shape',
        // `!` marks the record as external, so the creator keeps the type
        // verbatim instead of treating it as a `$`-prefixed entity type.
        '--field',
        'coords:!(double, double)',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 0);
    });

    test('an unmatched delimiter is a field-list format error', () async {
      await expectLater(
        _run(CreateCommand(), [
          'create',
          '--name',
          'Shape',
          '--field',
          'coords:(double, double',
          '--output',
          tmp.path,
          '--dry-run',
        ]),
        throwsA(isA<FieldListFormatException>()),
      );
    });

    test('an invalid variant is an invalid argument', () async {
      await expectLater(
        _run(CreateCommand(), [
          'create',
          '--name',
          'U',
          '--variant',
          'nocolon',
          '--output',
          tmp.path,
          '--dry-run',
        ]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('an invalid index is an invalid argument', () async {
      await expectLater(
        _run(CreateCommand(), [
          'create',
          '--name',
          'U',
          '--index',
          ':unique',
          '--output',
          tmp.path,
          '--dry-run',
        ]),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('NewCommand and EnumCommand', () {
    test('new creates a simple entity', () async {
      final code = await _run(NewCommand(), [
        'new',
        '--name',
        'Person',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 0);
    });

    test('enum creates an enum', () async {
      final code = await _run(EnumCommand(), [
        'enum',
        '--name',
        'Color',
        '--value',
        'red',
        '--value',
        'blue',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 0);
    });
  });

  group('AddFieldCommand', () {
    test('a missing entity is a runtime failure (exit 1)', () async {
      final code = await _run(AddFieldCommand(), [
        'add-field',
        '--name',
        'Missing',
        '--field',
        'x:int',
        '--output',
        tmp.path,
      ]);
      expect(code, 1);
    });
  });

  group('FromJsonCommand', () {
    test('a missing file path is a usage failure (exit 2)', () async {
      final code = await _run(FromJsonCommand(), ['from-json']);
      expect(code, 2);
    });

    test('a nonexistent file is a runtime failure (exit 1)', () async {
      final code = await _run(FromJsonCommand(), [
        'from-json',
        '${tmp.path}/nope.json',
      ]);
      expect(code, 1);
    });

    test('a JSON object becomes an entity', () async {
      final file = File('${tmp.path}/payload.json');
      await file.writeAsString(
        jsonEncode({
          'id': 1,
          'name': 'Ada',
          'address': {'city': 'Izmir'},
        }),
      );
      final code = await _run(FromJsonCommand(), [
        'from-json',
        file.path,
        '--name',
        'Payload',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 0);
    });
  });

  group('injected output sinks', () {
    test('a command result lands on the injected output sink', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CommandRunner<int>('zorphy_cli', '')
        ..addCommand(CreateCommand(output: out, errorOutput: err));
      final code = await runner.run([
        'create',
        '--name',
        'Shape',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 0);
      expect(out.toString(), contains('Created entity'));
      expect(err.toString(), isEmpty);
    });

    test('a command error lands on the injected error sink', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CommandRunner<int>('zorphy_cli', '')
        ..addCommand(FromJsonCommand(output: out, errorOutput: err));
      final code = await runner.run(['from-json', '${tmp.path}/nope.json']);
      expect(code, 1);
      expect(out.toString(), isEmpty);
      expect(err.toString(), contains('File not found'));
    });
  });
}
