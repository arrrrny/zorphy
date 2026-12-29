// Regression tests for arrrrny/zorphy issue #1455 — broken zorphy CLI
// commands. Each test fails on the unfixed tree (red) and passes after the
// fix (green). See the PR body for the red/green command + output evidence.
import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/build_commands.dart'
    show BuildCommand, WatchCommand;
import 'package:zorphy/src/cli/commands/inspect_commands.dart'
    show DoctorCommand;
import 'package:zorphy/src/cli/entity_creator.dart' show EntityCreator;
import 'package:zorphy/src/cli/generators/entity_template_generator.dart'
    show EntityTemplateGenerator;
import 'package:zorphy/src/cli/models/entity_config.dart'
    show
        EntityConfig,
        EnumConfig,
        FieldDefinition,
        UnionVariantDefinition,
        ZorphyArchetype;
import 'package:zorphy/src/cli/runner.dart' show buildZorphyRunner;
import 'package:zorphy/src/cli/services/version_checker.dart'
    show VersionChecker;
import 'package:zorphy/src/utils/naming_utils.dart' show NamingUtils;
import 'package:zorphy/src/version.dart' show packageVersion;

late Directory tmp;

/// Run the full CLI with [args], returning the exit code. A usage error
/// (unknown flag) maps to 2.
Future<int> cli(List<String> args) async {
  try {
    return (await buildZorphyRunner().run(args)) ?? 0;
  } on UsageException {
    return 2;
  }
}

void main() {
  setUp(() async => tmp = await Directory.systemTemp.createTemp('i1455'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('item 1: build --clean / watch drop --delete-conflicting-outputs', () {
    test(
      'default build no longer passes --delete-conflicting-outputs',
      () async {
        final seen = <List<String>>[];
        final code = await _runBuild((args) async {
          seen.add(args);
          return 0;
        }, ['build']);
        expect(code, 0);
        expect(seen.single, isNot(contains('--delete-conflicting-outputs')));
        expect(seen.single, ['run', 'build_runner', 'build']);
      },
    );

    test(
      '--clean runs build_runner clean as a SEPARATE process before build',
      () async {
        final seen = <List<String>>[];
        final code = await _runBuild((args) async {
          seen.add(args);
          return 0;
        }, ['build', '--clean']);
        expect(code, 0);
        expect(seen, [
          ['run', 'build_runner', 'clean'],
          ['run', 'build_runner', 'build'],
        ]);
      },
    );

    test('clean failure short-circuits before build', () async {
      final seen = <List<String>>[];
      final code = await _runBuild((args) async {
        seen.add(args);
        return args.contains('clean') ? 3 : 0;
      }, ['build', '--clean']);
      expect(code, 3);
      expect(seen, hasLength(1)); // build never ran
    });

    test('watch no longer passes --delete-conflicting-outputs', () async {
      final seen = <List<String>>[];
      final code = await _runWatch((args) async {
        seen.add(args);
        return 0;
      });
      expect(code, 0);
      expect(seen.single, isNot(contains('--delete-conflicting-outputs')));
      expect(seen.single, ['run', 'build_runner', 'watch']);
    });
  });

  group('item 2: invoke zorphy (not zorphy_cli)', () {
    test('the command runner is named zorphy', () {
      expect(buildZorphyRunner().executableName, 'zorphy');
    });

    test('VersionChecker verifies by running zorphy, not zorphy_cli', () async {
      final invoked = <String>[];
      final checker = VersionChecker(
        currentVersion: '3.11.8',
        processRunner: (executable, args) async {
          invoked.add(executable);
          if (args.contains('--version')) {
            return ProcessResult(1, 0, '3.11.9', '');
          }
          return ProcessResult(1, 0, '', '');
        },
      );
      final result = await checker.performUpdateAndVerify();
      expect(result.success, isTrue);
      expect(invoked, contains('zorphy'));
      expect(invoked, isNot(contains('zorphy_cli')));
    });
  });

  group('item 3: from-json nested objects emit as @ZorphyValue()', () {
    test('nested objects/arrays are values without a phantom principalKey', () async {
      final jsonFile = File('${tmp.path}/order.json');
      await jsonFile.writeAsString(
        jsonEncode({
          'id': '1',
          'name': 'Order',
          'address': {'city': 'Izmir', 'zip': '1'},
          'items': [
            {'sku': 'A1'},
          ],
        }),
      );
      final code = await cli([
        'from-json',
        jsonFile.path,
        '--name',
        'Order',
        '--output',
        '${tmp.path}/out',
      ]);
      expect(code, 0);

      final root = await File('${tmp.path}/out/order/order.dart')
          .readAsString();
      expect(root, contains('@ZorphyEntity(principalKey: #id)'));

      final address = await File(
        '${tmp.path}/out/order_address/order_address.dart',
      ).readAsString();
      expect(address, contains('@ZorphyValue()'));
      expect(address, isNot(contains('principalKey')));
      expect(address, isNot(contains('String get id')));

      final item = await File('${tmp.path}/out/order_item/order_item.dart')
          .readAsString();
      expect(item, contains('@ZorphyValue()'));
      expect(item, isNot(contains('String get id')));

      // Coverage note (review nitpick on #1474): a full compile/analyze of the
      // generated package is the ideal check, but `from-json` emits no pubspec
      // and the output lands in a temp dir outside the package, so a standalone
      // `dart analyze` would need a scaffold + resolve the test does not build.
      // The string assertions above pin the acceptance item (no phantom
      // principalKey/id on nested objects); the emitter's structural correctness
      // is covered by the package's emission suites. Recorded here per the
      // review body's "or record why string assertions suffice" alternative.
    });
  });

  group('item 4: subtypes/extends/union variant emission', () {
    EntityConfig entity({
      String name = 'Foo',
      List<FieldDefinition> fields = const [],
      String? extendsInterface,
      List<String> explicitSubtypes = const [],
    }) {
      return EntityConfig(
        name: name,
        fields: fields,
        archetype: ZorphyArchetype.entity,
        extendsInterface: extendsInterface,
        explicitSubtypes: explicitSubtypes,
      );
    }

    test('--extends omits principalKey (subtype inherits the root key)', () {
      final content = EntityTemplateGenerator.generate(
        entity(extendsInterface: 'Base'),
        const [],
      );
      expect(content, contains('@ZorphyEntity()'));
      expect(content, isNot(contains('principalKey')));
    });

    test('--subtypes emits explicitSubTypes on the root', () {
      final content = EntityTemplateGenerator.generate(
        entity(explicitSubtypes: ['A', 'B']),
        const [],
      );
      expect(content, contains('explicitSubTypes'));
      expect(content, contains(r'$A'));
      expect(content, contains(r'$B'));
    });

    test('--generate-subs propagates an entity parent archetype (not @ZorphyValue)', () {
      final parent = entity(name: 'Foo');
      final subtype = EntityConfig(
        name: 'Bar',
        fields: const [FieldDefinition(name: 'x', type: 'String')],
        archetype: ZorphyArchetype.entity,
      );
      final content = EntityTemplateGenerator.generateSubtype(
        parent,
        subtype,
        'Foo',
        false,
        const [],
      );
      expect(content, contains('@ZorphyEntity()'));
      expect(content, isNot(contains('@ZorphyValue()')));
      expect(content, isNot(contains('principalKey')));
      expect(content, contains(r'implements $Foo'));
    });

    test(
      'a union parent keeps @ZorphyValue() subtypes (variants are values)',
      () {
        final parent = EntityConfig(
          name: 'Shape',
          fields: const [],
          archetype: ZorphyArchetype.union,
          explicitSubtypes: const ['Circle'],
        );
        final subtype = EntityConfig(
          name: 'Circle',
          fields: const [FieldDefinition(name: 'r', type: 'double')],
          archetype: ZorphyArchetype.value,
        );
        final content = EntityTemplateGenerator.generateSubtype(
          parent,
          subtype,
          'Shape',
          true,
          const [],
        );
        expect(content, contains('@ZorphyValue()'));
      },
    );

    test(
      'union variant fields emit @ZorphyField(wireName:) when jsonName set',
      () {
        final config = EntityConfig(
          name: 'Result',
          fields: const [],
          archetype: ZorphyArchetype.union,
          variants: [
            UnionVariantDefinition(
              name: 'Ok',
              fields: [
                FieldDefinition(
                  name: 'value',
                  type: 'String',
                  jsonName: 'result',
                ),
              ],
            ),
          ],
        );
        final content = EntityTemplateGenerator.generate(config, const []);
        expect(content, contains(r"@ZorphyField(wireName: 'result')"));
      },
    );
  });

  group('item 5: first-class v3 wire types are primitives', () {
    test('isPrimitiveType recognises the five first-class wire types', () {
      for (final type in [
        'Duration',
        'Uri',
        'Uint8List',
        'BigInt',
        'ZorphyPatch',
      ]) {
        expect(
          NamingUtils.isPrimitiveType(type),
          isTrue,
          reason: '$type must be a primitive wire type',
        );
      }
    });

    test(
      'a Uint8List field is not dollar-prefixed and imports dart:typed_data',
      () async {
        final creator = EntityCreator(baseOutputDir: tmp.path);
        final result = await creator.create(
          EntityConfig(
            name: 'Blob',
            outputDir: tmp.path,
            fields: const [
              FieldDefinition(name: 'data', type: 'Uint8List'),
              FieldDefinition(name: 'dur', type: 'Duration'),
              FieldDefinition(name: 'uri', type: 'Uri'),
              FieldDefinition(name: 'big', type: 'BigInt'),
              FieldDefinition(name: 'patch', type: 'ZorphyPatch'),
            ],
            dryRun: true,
          ),
        );
        expect(result.isSuccess, isTrue, reason: result.error ?? '');
        expect(result.content, isNot(contains(r'$Uint8List')));
        expect(result.content, isNot(contains(r'$Duration')));
        expect(result.content, isNot(contains(r'$Uri')));
        expect(result.content, isNot(contains(r'$BigInt')));
        expect(result.content, isNot(contains(r'$ZorphyPatch')));
        expect(result.content, contains("import 'dart:typed_data';"));
      },
    );
  });

  group('item 6: createEnum stops emitting dead @JsonValue', () {
    test(
      'member:wire enums emit no @JsonValue and no json_annotation import',
      () async {
        final creator = EntityCreator(baseOutputDir: tmp.path);
        final result = await creator.createEnum(
          EnumConfig(
            name: 'State',
            outputDir: tmp.path,
            values: const ['active', 'inactive:INACTIVE'],
            dryRun: true,
          ),
        );
        expect(result.isSuccess, isTrue, reason: result.error ?? '');
        expect(result.content, isNot(contains('@JsonValue')));
        expect(result.content, isNot(contains('json_annotation')));
      },
    );
  });

  group('item 7: doctor --json logs go to stderr', () {
    test('a delete failure logs to stderr, leaving stdout pure JSON', () async {
      // A stale .zorphy.dart in a read-only subdirectory: the doctor tries to
      // delete it but cannot, logging 'could not delete' — the log path that
      // used to hit stdout and corrupt the JSON document under --json.
      await File(
        '${tmp.path}/pubspec.yaml',
      ).writeAsString("name: tmpproj\nenvironment:\n  sdk: '>=3.0.0 <4.0.0'\n");
      final sub = Directory('${tmp.path}/lib/sub')..createSync(recursive: true);
      await File('${sub.path}/stale.zorphy.dart').writeAsString('// stale\n');
      await Process.run('chmod', [
        '0555',
        sub.path,
      ]); // no write -> delete fails
      final out = StringBuffer();
      final err = StringBuffer();
      final runner = CommandRunner<int>('zorphy', '')
        ..addCommand(DoctorCommand(output: out, errorOutput: err));
      await runner.run(['doctor', '--dir', tmp.path, '--json']);
      // stdout is pure JSON (the log did not corrupt it).
      expect(jsonDecode(out.toString()) is Map<String, dynamic>, isTrue);
      // The log message went to stderr, not stdout.
      expect(err.toString(), contains('could not delete'));
      expect(out.toString(), isNot(contains('could not delete')));
      // Restore perms so the temp dir can be cleaned up.
      await Process.run('chmod', ['0755', sub.path]);
    });
  });

  group('item 8: dead flags, deterministic headers, migrate_v3 version', () {
    test('--filter and --package are gone from create', () async {
      for (final flag in ['--filter', '--package']) {
        final code = await cli([
          'create',
          '--name',
          'X',
          '--field',
          'a:String',
          flag,
        ]);
        expect(
          code,
          isNot(0),
          reason: '$flag should be rejected as a dead v2 flag',
        );
      }
    });

    test('entity scaffolds carry no timestamp header', () async {
      final creator = EntityCreator(baseOutputDir: tmp.path);
      final result = await creator.create(
        EntityConfig(
          name: 'NoTs',
          outputDir: tmp.path,
          fields: const [FieldDefinition(name: 'a', type: 'String')],
          dryRun: true,
        ),
      );
      expect(result.isSuccess, isTrue, reason: result.error ?? '');
      expect(result.content, isNot(contains('Generated at:')));
      expect(result.content, isNot(contains(RegExp(r'\d{4}-\d{2}-\d{2}T'))));
    });

    test('enum scaffolds carry no timestamp header', () async {
      final creator = EntityCreator(baseOutputDir: tmp.path);
      final result = await creator.createEnum(
        EnumConfig(
          name: 'NoTsEnum',
          outputDir: tmp.path,
          values: const ['a', 'b'],
          dryRun: true,
        ),
      );
      expect(result.isSuccess, isTrue, reason: result.error ?? '');
      expect(result.content, isNot(contains('Generated at:')));
    });

    test(
      'migrate_v3 --version reports the package version, not 3.0.0',
      () async {
        final result = await Process.run(Platform.resolvedExecutable, [
          'run',
          'bin/migrate_v3.dart',
          '--version',
        ], workingDirectory: '.');
        expect(result.exitCode, 0, reason: result.stderr.toString());
        expect(result.stdout, contains(packageVersion));
        expect(result.stdout, isNot(contains('migrate_v3 3.0.0')));
      },
    );
  });
}

/// Run BuildCommand/WatchCommand with an injectable build_runner, capturing
/// the argument vectors.
Future<int?> _runBuild(
  Future<int> Function(List<String>) buildRunner,
  List<String> args,
) async {
  final command = BuildCommand(buildRunner: buildRunner);
  return (CommandRunner<int>('zorphy', '')..addCommand(command)).run(args);
}

Future<int?> _runWatch(Future<int> Function(List<String>) buildRunner) async {
  final command = WatchCommand(buildRunner: buildRunner);
  return (CommandRunner<int>('zorphy', '')..addCommand(command)).run(['watch']);
}
