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
    test('every command names and describes itself', () {
      for (final command in <Command<int>>[
        CreateCommand(),
        NewCommand(),
        EnumCommand(),
        AddFieldCommand(),
        FromJsonCommand(),
      ]) {
        expect(command.name, isNotEmpty);
        expect(command.description, isNotEmpty);
      }
    });

    test('the create help keeps its hyphenated flags and phrases', () {
      final usage = CreateCommand().argParser.usage;
      expect(usage, contains('Principal-key'));
      expect(usage, contains('comma-separated'));
      expect(usage, contains('Replay-safety'));
      expect(usage, contains('--no-replay-safe'));
      expect(usage, contains('Preview without writing'));
    });

    test('new describes its quick-create shortcut', () {
      expect(NewCommand().description, 'Quick-create a simple entity');
    });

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
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Invalid variant format'),
          ),
        ),
      );
    });

    test('a variant with an empty name is an invalid argument', () async {
      await expectLater(
        _run(CreateCommand(), [
          'create',
          '--name',
          'U',
          '--archetype',
          'union',
          '--variant',
          ':radius:double',
          '--output',
          tmp.path,
          '--dry-run',
        ]),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Invalid variant format'),
          ),
        ),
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

    test('string-form variants become union members', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Shape',
        '--archetype',
        'union',
        '--variant',
        'Circle:radius:double',
        '--variant',
        'Empty:',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      // The exit code alone cannot tell both variants from one: assert the
      // emitted factories, so a dropped or renamed member fails here.
      final source = await File('${tmp.path}/shape/shape.dart').readAsString();
      expect(
        source,
        contains(r'factory $Shape.circle({required double radius}) = $Circle;'),
      );
      expect(source, contains(r'factory $Shape.empty() = $Empty;'));
    });

    test('an intent records its replay-safety decision', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Intent',
        '--archetype',
        'intent',
        '--replay-safe',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      // The flag must reach the annotation, not just parse: asserting the
      // exit code alone passes when `--replay-safe` maps to false.
      final source = await File('${tmp.path}/intent/intent.dart')
          .readAsString();
      expect(source, contains('@ZorphyIntent(replaySafe: true)'));
    });

    test('a blocked output directory is a runtime failure (exit 1)', () async {
      // A FILE where the output directory should be: the creator catches the
      // I/O failure and reports it instead of crashing.
      final blocked = File('${tmp.path}/blocked')..writeAsStringSync('');
      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CommandRunner<int>('zorphy_cli', '')
        ..addCommand(CreateCommand(output: out, errorOutput: err));
      final code = await runner.run([
        'create',
        '--name',
        'Blocked',
        '--output',
        blocked.path,
      ]);
      expect(code, 1);
      expect(err.toString(), isNotEmpty);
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

    test('a --type-param reaches the generated generic declaration', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Box',
        '--type-param',
        'T',
        '--field',
        'label:String',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      final generated = File('${tmp.path}/box/box.dart').readAsStringSync();
      expect(generated, contains(r'class $Box<T>'));
    });

    test('an invalid --type-param is an invalid argument', () async {
      await expectLater(
        _run(CreateCommand(), [
          'create',
          '--name',
          'X',
          '--type-param',
          'class',
          '--output',
          tmp.path,
          '--dry-run',
        ]),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('Invalid --type-param'),
          ),
        ),
      );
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

    test('new reports a blocked output directory (exit 1)', () async {
      final blocked = File('${tmp.path}/blocked-new')..writeAsStringSync('');
      final err = StringBuffer();
      final runner = CommandRunner<int>('zorphy_cli', '')
        ..addCommand(NewCommand(errorOutput: err));
      final code = await runner.run([
        'new',
        '--name',
        'Blocked',
        '--output',
        blocked.path,
      ]);
      expect(code, 1);
      expect(err.toString(), isNotEmpty);
    });

    test('enum reports a blocked output directory (exit 1)', () async {
      final blocked = File('${tmp.path}/blocked-enum')..writeAsStringSync('');
      final err = StringBuffer();
      final runner = CommandRunner<int>('zorphy_cli', '')
        ..addCommand(EnumCommand(errorOutput: err));
      final code = await runner.run([
        'enum',
        '--name',
        'Blocked',
        '--value',
        'a',
        '--output',
        blocked.path,
      ]);
      expect(code, 1);
      expect(err.toString(), isNotEmpty);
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

    test('grows an existing entity', () async {
      final created = await _run(CreateCommand(), [
        'create',
        '--name',
        'Grow',
        '--output',
        tmp.path,
      ]);
      expect(created, 0);
      final code = await _run(AddFieldCommand(), [
        'add-field',
        '--name',
        'Grow',
        '--field',
        'extra:int',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      // The field must land in the entity: an add-field that silently
      // appends nothing still exits 0.
      final source = await File('${tmp.path}/grow/grow.dart').readAsString();
      expect(source, contains('int get extra;'));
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

    test('rich JSON infers scalars, nested objects and lists', () async {
      final file = File('${tmp.path}/rich.json');
      await file.writeAsString(
        jsonEncode({
          'title': 'x',
          'createdAt': '2024-01-01T00:00:00.000Z',
          'ratio': 1.5,
          'active': true,
          'tags': ['a'],
          'address?': {'city': 'Izmir'},
          'items': [
            {'id': 1},
          ],
          'categories': [
            {'id': 1},
          ],
          'boxes': [
            {'id': 1},
          ],
          'nothing': null,
        }),
      );
      final code = await _run(FromJsonCommand(), [
        'from-json',
        file.path,
        '--name',
        'Rich',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      // Representative inferred types: the JSON shape must reach the emitted
      // fields, not merely run without error.
      final source = await File('${tmp.path}/rich/rich.dart').readAsString();
      expect(source, contains('String get title;'));
      expect(source, contains('DateTime get createdAt;'));
      expect(source, contains('double get ratio;'));
      expect(source, contains('bool get active;'));
      expect(source, contains(r'$RichAddress? get address;'));
      expect(source, contains(r'List<$RichItem> get items;'));
      expect(source, contains('Object? get nothing;'));
    });

    test('generates nested entity files and emits dynamic (not dynamic?) for null', () async {
      // The issue's exact fixture: a nested object, an object array, and a null.
      final file = File('${tmp.path}/order.json');
      await file.writeAsString(
        jsonEncode({
          'id': '1',
          'address': {'city': 'Izmir'},
          'items': [
            {'sku': 'A1'},
          ],
          'note': null,
        }),
      );
      final code = await _run(FromJsonCommand(), [
        'from-json',
        file.path,
        '--name',
        'Order',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);

      // The nested entities the root imports are generated alongside the root.
      expect(
        File('${tmp.path}/order_address/order_address.dart').existsSync(),
        isTrue,
        reason: 'order_address/order_address.dart must be generated',
      );
      expect(
        File('${tmp.path}/order_item/order_item.dart').existsSync(),
        isTrue,
        reason: 'order_item/order_item.dart must be generated',
      );
      final nestedAddress = await File(
        '${tmp.path}/order_address/order_address.dart',
      ).readAsString();
      expect(nestedAddress, contains('String get city;'));
      final nestedItem = await File('${tmp.path}/order_item/order_item.dart')
          .readAsString();
      expect(nestedItem, contains('String get sku;'));

      final root = await File('${tmp.path}/order/order.dart').readAsString();
      // A null JSON value is an allowed `Object?` inference, never `dynamic?`.
      expect(root, contains('Object? get note;'));
      expect(root, isNot(contains('dynamic? get note;')));
    });

    test(
      'a nested entity scaffold failure is a runtime failure (exit 1)',
      () async {
        // #1389: a failing nested create must not leave the root emitted with
        // dangling imports while exiting 0. Block the nested `order_address`
        // dir by placing a regular file there, so the nested create fails while
        // the root's own dir is free.
        final file = File('${tmp.path}/order.json');
        await file.writeAsString(
          jsonEncode({
            'id': 1,
            'address': {'city': 'Izmir'},
          }),
        );
        File('${tmp.path}/order_address').writeAsStringSync('');
        final err = StringBuffer();
        final runner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(FromJsonCommand(errorOutput: err));
        final code = await runner.run([
          'from-json',
          file.path,
          '--name',
          'Order',
          '--output',
          tmp.path,
        ]);
        expect(code, 1);
        expect(err.toString(), isNotEmpty);
        expect(
          File('${tmp.path}/order/order.dart').existsSync(),
          isFalse,
          reason: 'the root must not be emitted when a nested entity failed',
        );
      },
    );

    test(
      'a nested grandchild scaffold failure aborts the root (exit 1)',
      () async {
        final file = File('${tmp.path}/deep.json');
        await file.writeAsString(
          jsonEncode({
            'id': 1,
            'address': {
              'city': {'name': 'Izmir'},
            },
          }),
        );
        File('${tmp.path}/order_address_city').writeAsStringSync('');
        final err = StringBuffer();
        final runner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(FromJsonCommand(errorOutput: err));
        final code = await runner.run([
          'from-json',
          file.path,
          '--name',
          'Order',
          '--output',
          tmp.path,
        ]);
        expect(code, 1);
        expect(err.toString(), isNotEmpty);
        expect(
          File('${tmp.path}/order/order.dart').existsSync(),
          isFalse,
          reason: 'a failed grandchild must abort the root',
        );
      },
    );

    test('a blocked output directory is a runtime failure (exit 1)', () async {
      final payload = File('${tmp.path}/blocked_payload.json');
      await payload.writeAsString(jsonEncode({'id': 1}));
      final blocked = File('${tmp.path}/blocked-json')..writeAsStringSync('');
      final err = StringBuffer();
      final runner = CommandRunner<int>('zorphy_cli', '')
        ..addCommand(FromJsonCommand(errorOutput: err));
      final code = await runner.run([
        'from-json',
        payload.path,
        '--name',
        'Blocked',
        '--output',
        blocked.path,
      ]);
      expect(code, 1);
      expect(err.toString(), isNotEmpty);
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
      final lines = out.toString().split('\n');
      expect(lines[0], startsWith('Created entity: '));
      expect(lines[1], isEmpty);
      expect(lines[2], 'Next steps:');
      expect(lines[3], '  1. Run: dart run build_runner build');
      expect(lines[4], startsWith('  2. Import and use your '));
      expect(err.toString(), isEmpty);
    });

    test(
      'new writes its created-entity line to the injected output sink',
      () async {
        final out = StringBuffer();
        final err = StringBuffer();
        final runner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(NewCommand(output: out, errorOutput: err));
        final code = await runner.run([
          'new',
          '--name',
          'Person',
          '--output',
          tmp.path,
          '--dry-run',
        ]);
        expect(code, 0);
        expect(out.toString(), contains('Created entity: '));
        expect(err.toString(), isEmpty);
      },
    );

    test(
      'enum writes its created-enum line to the injected output sink',
      () async {
        final out = StringBuffer();
        final err = StringBuffer();
        final runner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(EnumCommand(output: out, errorOutput: err));
        final code = await runner.run([
          'enum',
          '--name',
          'Color',
          '--value',
          'red',
          '--output',
          tmp.path,
          '--dry-run',
        ]);
        expect(code, 0);
        expect(out.toString(), contains('Created enum: '));
        expect(err.toString(), isEmpty);
      },
    );

    test(
      'add-field reports the field count on success and the error on failure',
      () async {
        final created = await _run(CreateCommand(), [
          'create',
          '--name',
          'Grow',
          '--output',
          tmp.path,
        ]);
        expect(created, 0);

        final out = StringBuffer();
        final err = StringBuffer();
        final okRunner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(AddFieldCommand(output: out, errorOutput: err));
        final ok = await okRunner.run([
          'add-field',
          '--name',
          'Grow',
          '--field',
          'extra:int',
          '--output',
          tmp.path,
        ]);
        expect(ok, 0);
        expect(out.toString(), contains('Added 1 field(s) to Grow'));
        expect(err.toString(), isEmpty);

        final failOut = StringBuffer();
        final failErr = StringBuffer();
        final failRunner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(AddFieldCommand(output: failOut, errorOutput: failErr));
        final failed = await failRunner.run([
          'add-field',
          '--name',
          'Missing',
          '--field',
          'x:int',
          '--output',
          tmp.path,
        ]);
        expect(failed, 1);
        expect(failErr.toString(), isNotEmpty);
        expect(failOut.toString(), isEmpty);
      },
    );

    test(
      'from-json reports a missing path and a created entity on the sinks',
      () async {
        final pathOut = StringBuffer();
        final pathErr = StringBuffer();
        final pathRunner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(FromJsonCommand(output: pathOut, errorOutput: pathErr));
        final usage = await pathRunner.run(['from-json']);
        expect(usage, 2);
        expect(pathErr.toString(), contains('Error: JSON file path required'));
        expect(pathOut.toString(), isEmpty);

        final file = File('${tmp.path}/sink.json');
        await file.writeAsString(jsonEncode({'id': 1}));
        final out = StringBuffer();
        final err = StringBuffer();
        final okRunner = CommandRunner<int>('zorphy_cli', '')
          ..addCommand(FromJsonCommand(output: out, errorOutput: err));
        final code = await okRunner.run([
          'from-json',
          file.path,
          '--name',
          'Payload',
          '--output',
          tmp.path,
          '--dry-run',
        ]);
        expect(code, 0);
        expect(out.toString(), contains('Created entity: '));
        expect(err.toString(), isEmpty);
      },
    );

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

  group('v3 scaffolding flags (issue #1456)', () {
    test('create emits field annotations from the meta grammar', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Payment2',
        '--field',
        'id:String',
        '--field',
        'ssn:String:json=ssn;redacted',
        '--field',
        'active:bool:domainBool',
        '--field',
        'score:int:includeInDigest=false',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      final file = File('${tmp.path}/payment2/payment2.dart');
      final content = file.readAsStringSync();
      expect(content, contains("@ZorphyField(wireName: 'ssn')"));
      expect(content, contains('@ZorphyRedacted()'));
      expect(content, contains('@ZorphyDomainBool()'));
      expect(content, contains('@ZorphyField(includeInDigest: false)'));
    });

    test(
      'create emits entity schemaVersion/migrateWireName/discriminator',
      () async {
        final code = await _run(CreateCommand(), [
          'create',
          '--name',
          'Order',
          '--field',
          'id:String',
          '--schema-version',
          '2',
          '--migrate-wire-name',
          'migrateEntity',
          '--discriminator',
          'kind',
          '--output',
          tmp.path,
          '--dry-run',
        ]);
        expect(code, 0);
        // Re-run without dry-run to inspect the written file.
        final code2 = await _run(CreateCommand(), [
          'create',
          '--name',
          'Order2',
          '--field',
          'id:String',
          '--schema-version',
          '2',
          '--migrate-wire-name',
          'migrateEntity',
          '--output',
          tmp.path,
        ]);
        expect(code2, 0);
        final content = File('${tmp.path}/order2/order2.dart')
            .readAsStringSync();
        expect(content, contains('schemaVersion: 2'));
        expect(content, contains('migrateWireName: #migrateEntity'));
      },
    );

    test('create emits intent name and identity symbols', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Pay',
        '--archetype',
        'intent',
        '--replay-safe',
        '--intent-name',
        'PayIntent',
        '--intent-identity',
        'target,refreshKey',
        '--field',
        'target:String',
        '--field',
        'refreshKey:String',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      final content = File('${tmp.path}/pay/pay.dart').readAsStringSync();
      expect(content, contains("name: 'PayIntent'"));
      expect(content, contains('identity: [#target, #refreshKey]'));
    });

    test('create emits a path index with @ZorphyIndex.path', () async {
      final code = await _run(CreateCommand(), [
        'create',
        '--name',
        'Order3',
        '--field',
        'id:String',
        '--index-path',
        'current.observedAtMillis',
        '--output',
        tmp.path,
      ]);
      expect(code, 0);
      final content = File('${tmp.path}/order3/order3.dart').readAsStringSync();
      expect(
        content,
        contains("@ZorphyIndex.path(['current.observedAtMillis'])"),
      );
    });

    test('an invalid --schema-version is a clean argument error', () async {
      await expectLater(
        _run(CreateCommand(), [
          'create',
          '--name',
          'Bad',
          '--schema-version',
          'two',
          '--output',
          tmp.path,
        ]),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
