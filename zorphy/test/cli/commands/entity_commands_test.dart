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

    test('an explicit --replay-safe reaches an intent config', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Command',
        '--archetype',
        'intent',
        '--replay-safe',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 0);
    });

    test('a valid variant list parses into union variants', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Shape',
        '--archetype',
        'union',
        '--variant',
        'Circle:radius:double',
        '--variant',
        'Bare:',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 0);
    });

    test('a union with no variant is a failure result (exit 1)', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Shape',
        '--archetype',
        'union',
        '--output',
        tmp.path,
        '--dry-run',
      ]);
      expect(code, 1);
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

    test('a failed new scaffold is a runtime failure (exit 1)', () async {
      // The output path is an existing FILE, so the entity directory cannot
      // be created and the creator returns a failure result.
      final blocker = File('${tmp.path}/blocked')..writeAsStringSync('');
      final code = await _run(NewCommand(), [
        'new',
        '--name',
        'Person',
        '--output',
        blocker.path,
      ]);
      expect(code, 1);
    });

    test('a failed enum scaffold is a runtime failure (exit 1)', () async {
      final blocker = File('${tmp.path}/blocked')..writeAsStringSync('');
      final code = await _run(EnumCommand(), [
        'enum',
        '--name',
        'Color',
        '--value',
        'red',
        '--output',
        blocker.path,
      ]);
      expect(code, 1);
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

    test('adds a field to an existing entity', () async {
      // add-field reads the entity from disk, so it is created for real.
      final created = await _run(CreateCommand(), [
        'create',
        '--name',
        'Person',
        '--field',
        'name:String',
        '--output',
        tmp.path,
      ]);
      expect(created, 0);
      final code = await _run(AddFieldCommand(), [
        'add-field',
        '--name',
        'Person',
        '--field',
        'age:int',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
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

    test('a scaffold failure is a runtime failure (exit 1)', () async {
      final file = File('${tmp.path}/payload.json');
      await file.writeAsString(jsonEncode({'id': 1}));
      final blocker = File('${tmp.path}/blocked')..writeAsStringSync('');
      final code = await _run(FromJsonCommand(), [
        'from-json',
        file.path,
        '--name',
        'Payload',
        '--output',
        blocker.path,
      ]);
      expect(code, 1);
    });

    test('nullable keys, nested lists and scalar kinds are inferred', () async {
      final file = File('${tmp.path}/payload.json');
      await file.writeAsString(
        jsonEncode({
          // A trailing `?` marks the field nullable.
          'age?': 3,
          'score': 1.5,
          'ok': true,
          'tags': ['a'],
          // A list of objects becomes a nested entity per singular name:
          // -ies, -es and -s all reduce to the singular.
          'categories': [
            {'id': 1},
          ],
          'boxes': [
            {'id': 2},
          ],
          'items': [
            {'id': 3},
          ],
        }),
      );
      final code = await _run(FromJsonCommand(), [
        'from-json',
        file.path,
        '--name',
        'Payload',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);

      // The exit code only proves the command ran: read the scaffold to pin
      // what the inference actually produced.
      final generated = await File('${tmp.path}/payload/payload.dart')
          .readAsString();
      // A trailing `?` marks the field nullable instead of renaming it.
      expect(generated, contains('int? get age;'));
      // Scalar values keep their inferred kinds.
      expect(generated, contains('double get score;'));
      expect(generated, contains('bool get ok;'));
      // Object lists become nested entities named by their singular.
      expect(generated, contains(r'List<$PayloadCategory> get categories;'));
      expect(generated, contains(r'List<$PayloadBox> get boxes;'));
      expect(generated, contains(r'List<$PayloadItem> get items;'));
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
