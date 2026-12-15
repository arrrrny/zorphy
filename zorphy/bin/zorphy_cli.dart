#!/usr/bin/env dart

/// Zorphy CLI - A command-line tool for generating and managing Zorphy entities
///
/// This CLI is designed to make it easy for AI agents and developers to create
/// Zorphy entity classes with proper structure and organization.
library;

import 'dart:io';
import 'dart:convert';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;
import 'package:zorphy/zorphy_cli.dart';

Future<void> main(List<String> args) async {
  var showVersion = false;

  if (args.contains('-v') || args.contains('--version')) {
    showVersion = true;
  }

  final runner =
      CommandRunner<void>(
          'zorphy_cli',
          'Zorphy Entity Generator for AI Agents & Developers',
        )
        ..addCommand(_CreateCommand())
        ..addCommand(_NewCommand())
        ..addCommand(_EnumCommand())
        ..addCommand(_AddFieldCommand())
        ..addCommand(_ListCommand())
        ..addCommand(_BuildCommand())
        ..addCommand(_WatchCommand())
        ..addCommand(_FromJsonCommand())
        ..addCommand(_ValidateCommand())
        ..addCommand(_SelfUpdateCommand())
        ..addCommand(_DoctorCommand());

  try {
    if (showVersion) {
      print('Zorphy CLI version $packageVersion');
      exit(0);
    }
    await runner.run(args);
  } catch (e) {
    print('Error: $e');
    exit(1);
  }
}

class _CreateCommand extends Command<void> {
  @override
  String get name => 'create';

  @override
  String get description => 'Create a new Zorphy entity with fields';

  _CreateCommand() {
    argParser.addOption(
      'name',
      abbr: 'n',
      mandatory: true,
      help: 'Entity name',
    );
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addOption('package', abbr: 'p', help: 'Package name');
    argParser.addOption(
      'archetype',
      defaultsTo: 'entity',
      allowed: ZorphyArchetype.values.map((value) => value.name).toList(),
      help: 'V3 archetype: entity, value, union, state, or intent',
    );
    argParser.addOption(
      'principal-key',
      defaultsTo: 'id',
      help:
          'Principal-key field for an entity — one name (`id`), or an '
          'ordered comma-separated list for a COMPOSITE identity '
          '(`sellerId,sku`)',
    );
    argParser.addFlag(
      'replay-safe',
      defaultsTo: false,
      help: 'Replay-safety decision for an intent (use --no-replay-safe for false)',
    );
    argParser.addFlag('filter', help: 'Enable type-safe filters');
    argParser.addMultiOption(
      'field',
      splitCommas: false,
      help: 'Add field: "name:type"',
    );
    argParser.addMultiOption(
      'index',
      splitCommas: false,
      help:
          'Declare @ZorphyIndex on an entity: "field[,field...]" with an '
          'optional ":unique" suffix (e.g. --index sellerId,channel or '
          '--index sellerId,sku:unique); repeatable',
    );
    argParser.addMultiOption(
      'variant',
      splitCommas: false,
      help: 'Add union variant: "Variant:field:type"',
    );
    argParser.addOption('extends', help: 'Interface to extend');
    argParser.addMultiOption('subtypes', help: 'Explicit subtypes');
    argParser.addFlag('generate-subs', help: 'Generate subtype files');
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<void> run() async {
    final name = argResults!['name'] as String;
    final output = argResults!['output'] as String?;
    final fields = (argResults!['field'] as List<String>)
        .expand((f) => _parseFields(f))
        .map((f) => FieldDefinition.parse(f))
        .toList();

    final config = EntityConfig(
      name: name,
      outputDir: output,
      packageName: argResults!['package'] as String?,
      fields: fields,
      archetype: ZorphyArchetype.values.byName(
        argResults!['archetype'] as String,
      ),
      principalKey: argResults!['principal-key'] as String,
      replaySafe: argResults!.wasParsed('replay-safe')
          ? argResults!['replay-safe'] as bool
          : null,
      variants: _parseVariants(argResults!['variant'] as List<String>),
      indexes: [
        for (final raw in argResults!['index'] as List<String>)
          IndexDefinition.parse(raw),
      ],
      generateFilter: argResults!['filter'] as bool,
      extendsInterface: argResults!['extends'] as String?,
      explicitSubtypes: argResults!['subtypes'] as List<String>,
      generateSubtypes: argResults!['generate-subs'] as bool,
      dryRun: argResults!['dry-run'] as bool,
    );

    final creator = EntityCreator(baseOutputDir: output);
    final result = await creator.create(config);

    if (result.isSuccess) {
      print('Created entity: ${result.filePath}');
      print('');
      print('Next steps:');
      print('  1. Run: dart run build_runner build');
      print('  2. Import and use your ${config.className} class');
    } else {
      print('${result.error}');
      exit(1);
    }
  }

  List<UnionVariantDefinition> _parseVariants(List<String> inputs) {
    return inputs.map((input) {
      final separator = input.indexOf(':');
      if (separator <= 0) {
        throw ArgumentError(
          'Invalid variant format: "$input". Expected "Variant:field:type".',
        );
      }
      final name = input.substring(0, separator).trim();
      final fieldSource = input.substring(separator + 1).trim();
      return UnionVariantDefinition(
        name: name,
        fields: fieldSource.isEmpty
            ? const []
            : _parseFields(fieldSource).map(FieldDefinition.parse).toList(),
      );
    }).toList();
  }
}

/// Splits a comma-separated field list, keeping commas nested in a generic
/// type argument (`Map<String, int>`) inside the field they belong to.
List<String> _parseFields(String input) {
  var depth = 0;
  final fields = <String>[];
  var current = '';

  for (final char in input.split('')) {
    if (char == '<') depth++;
    if (char == '>') depth--;
    if (char == ',' && depth == 0) {
      if (current.trim().isNotEmpty) {
        fields.add(current.trim());
      }
      current = '';
    } else {
      current += char;
    }
  }
  if (current.trim().isNotEmpty) {
    fields.add(current.trim());
  }
  return fields;
}

class _NewCommand extends Command<void> {
  @override
  String get name => 'new';

  @override
  String get description => 'Quick-create a simple entity';

  _NewCommand() {
    argParser.addOption(
      'name',
      abbr: 'n',
      mandatory: true,
      help: 'Entity name',
    );
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addFlag('filter', help: 'Enable filters');
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<void> run() async {
    final config = EntityConfig(
      name: argResults!['name'] as String,
      outputDir: argResults!['output'] as String?,
      generateFilter: argResults!['filter'] as bool,
      dryRun: argResults!['dry-run'] as bool,
    );

    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    final result = await creator.create(config);

    if (result.isSuccess) {
      print('Created entity: ${result.filePath}');
    } else {
      print('${result.error}');
      exit(1);
    }
  }
}

class _EnumCommand extends Command<void> {
  @override
  String get name => 'enum';

  @override
  String get description => 'Create a new enum';

  _EnumCommand() {
    argParser.addOption('name', abbr: 'n', mandatory: true, help: 'Enum name');
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addMultiOption('value', help: 'Enum values');
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<void> run() async {
    final config = EnumConfig(
      name: argResults!['name'] as String,
      outputDir: argResults!['output'] as String?,
      values: argResults!['value'] as List<String>,
      dryRun: argResults!['dry-run'] as bool,
    );

    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    final result = await creator.createEnum(config);

    if (result.isSuccess) {
      print('Created enum: ${result.filePath}');
    } else {
      print('${result.error}');
      exit(1);
    }
  }
}

class _AddFieldCommand extends Command<void> {
  @override
  String get name => 'add-field';

  @override
  String get description => 'Add field(s) to an existing entity';

  _AddFieldCommand() {
    argParser.addOption(
      'name',
      abbr: 'n',
      mandatory: true,
      help: 'Entity name',
    );
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addMultiOption(
      'field',
      splitCommas: false,
      help: 'Field: "name:type"',
    );
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<void> run() async {
    final fields = (argResults!['field'] as List<String>)
        .expand((f) => _parseFields(f))
        .map((f) => FieldDefinition.parse(f))
        .toList();

    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    final result = await creator.addFields(
      argResults!['name'] as String,
      fields,
      outputDir: argResults!['output'] as String?,
      dryRun: argResults!['dry-run'] as bool,
    );

    if (result.isSuccess) {
      print('Added ${fields.length} field(s) to ${result.className}');
    } else {
      print('${result.error}');
      exit(1);
    }
  }
}

class _ListCommand extends Command<void> {
  @override
  String get name => 'list';

  @override
  String get description => 'List all Zorphy entities';

  _ListCommand() {
    argParser.addOption('output', abbr: 'o', help: 'Directory to search');
  }

  @override
  Future<void> run() async {
    final dir = argResults!['output'] as String? ?? 'lib/src/domain/entities';
    final entityDir = Directory(dir);

    if (!await entityDir.exists()) {
      print('No entities found. Directory does not exist: $dir');
      return;
    }

    const archetypes = {
      'ZorphyEntity',
      'ZorphyValue',
      'ZorphyUnion',
      'ZorphyState',
      'ZorphyIntent',
    };
    final declarations = <(String, String)>[];
    await for (final entity in entityDir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File ||
          !entity.path.endsWith('.dart') ||
          entity.path.endsWith('.g.dart') ||
          entity.path.endsWith('.zorphy.dart') ||
          entity.path.endsWith('.freezed.dart')) {
        continue;
      }
      final parsed = parseString(
        content: await entity.readAsString(),
        throwIfDiagnostics: false,
      );
      for (final declaration in parsed.unit.declarations) {
        if (declaration is! ClassDeclaration) continue;
        for (final annotation in declaration.metadata) {
          final name = annotation.name.name;
          if (archetypes.contains(name)) {
            declarations.add((
              declaration.namePart.typeName.lexeme.replaceAll(r'$', ''),
              annotation.toSource(),
            ));
          }
        }
      }
    }
    declarations.sort((a, b) => a.$1.compareTo(b.$1));

    print('Zorphy v3 declarations in $dir:');
    print('');
    for (final (name, annotation) in declarations) {
      print('  $name — $annotation');
    }
  }
}

/// Runs [process] to completion while forwarding interrupt/terminate signals
/// to it, so a Ctrl-C or `kill` on the CLI never orphans the build_runner
/// child. [signalStreams] is injectable for tests; it defaults to watching
/// SIGINT + SIGTERM (unsupported on Windows, where the child inherits the
/// console instead).
///
/// Returns the child's exit code and cancels every subscription before
/// returning.
Future<int> awaitWithSignalForwarding(
  Process process, {
  List<Stream<ProcessSignal>>? signalStreams,
}) async {
  final streams =
      signalStreams ??
      [
        if (!Platform.isWindows) ProcessSignal.sigint.watch(),
        if (!Platform.isWindows) ProcessSignal.sigterm.watch(),
      ];
  final subscriptions = [
    for (final stream in streams) stream.listen(process.kill),
  ];
  try {
    return await process.exitCode;
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  }
}

/// The shell exit code for a child result: a child killed by signal N has a
/// negative code, which `exit` cannot take, so it maps to the conventional
/// `128 + N` (SIGTERM → 143, SIGINT → 130).
int _shellExitCode(int code) => code < 0 ? 128 - code : code;

class _BuildCommand extends Command<void> {
  @override
  String get name => 'build';

  @override
  String get description => 'Run code generation';

  _BuildCommand() {
    argParser.addFlag('watch', abbr: 'w', help: 'Watch for changes');
    argParser.addFlag('clean', abbr: 'c', help: 'Clean before build');
  }

  @override
  Future<void> run() async {
    final isClean = argResults!['clean'] as bool;

    final args = [
      'run',
      'build_runner',
      'build',
      '--delete-conflicting-outputs',
    ];
    if (isClean) args.insert(2, 'clean');

    final process = await Process.start(
      'dart',
      args,
      mode: ProcessStartMode.inheritStdio,
    );
    final code = await awaitWithSignalForwarding(process);
    if (code != 0) exit(_shellExitCode(code));
  }
}

class _WatchCommand extends Command<void> {
  @override
  String get name => 'watch';

  @override
  String get description => 'Watch for changes and rebuild';

  @override
  Future<void> run() async {
    final process = await Process.start('dart', [
      'run',
      'build_runner',
      'watch',
      '--delete-conflicting-outputs',
    ], mode: ProcessStartMode.inheritStdio);
    final code = await awaitWithSignalForwarding(process);
    if (code != 0) exit(_shellExitCode(code));
  }
}

class _FromJsonCommand extends Command<void> {
  @override
  String get name => 'from-json';

  @override
  String get description => 'Create entity from JSON file';

  _FromJsonCommand() {
    argParser.addOption('name', abbr: 'n', help: 'Entity name');
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addFlag(
      'prefix-nested',
      defaultsTo: true,
      help: 'Prefix nested entities',
    );
    argParser.addFlag('filter', help: 'Enable filters');
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<void> run() async {
    if (argResults!.rest.isEmpty) {
      print('Error: JSON file path required');
      exit(1);
    }

    final file = File(argResults!.rest.first);
    if (!await file.exists()) {
      print('Error: File not found: ${file.path}');
      exit(1);
    }

    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final name =
        argResults!['name'] as String? ?? p.basenameWithoutExtension(file.path);

    final fields = <FieldDefinition>[];
    final nested = <Map<String, dynamic>>[];

    _parseJsonFields(json, fields, nested, prefix: name);

    final config = EntityConfig(
      name: name,
      outputDir: argResults!['output'] as String?,
      fields: fields,
      generateFilter: argResults!['filter'] as bool,
      prefixNested: argResults!['prefix-nested'] as bool,
      dryRun: argResults!['dry-run'] as bool,
    );

    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    final result = await creator.create(config);

    if (result.isSuccess) {
      print('Created entity: ${result.filePath}');
    } else {
      print('${result.error}');
      exit(1);
    }
  }

  void _parseJsonFields(
    Map<String, dynamic> json,
    List<FieldDefinition> fields,
    List<Map<String, dynamic>> nested, {
    required String prefix,
  }) {
    for (final entry in json.entries) {
      final key = entry.key;
      final value = entry.value;

      final isNullable = key.endsWith('?');
      final fieldName = isNullable ? key.substring(0, key.length - 1) : key;

      if (value is Map<String, dynamic>) {
        final nestedName = NamingUtils.toPascalCase(fieldName);
        nested.add({'name': '$prefix$nestedName', 'json': value});
        fields.add(
          FieldDefinition(
            name: fieldName,
            type: '\$$prefix$nestedName',
            nullable: isNullable,
          ),
        );
      } else if (value is List && value.isNotEmpty && value.first is Map) {
        final nestedName = NamingUtils.toPascalCase(_singularize(fieldName));
        nested.add({
          'name': '$prefix$nestedName',
          'json': value.first as Map<String, dynamic>,
        });
        fields.add(
          FieldDefinition(
            name: fieldName,
            type: 'List<\$$prefix$nestedName>',
            nullable: isNullable,
          ),
        );
      } else {
        final type = _inferType(value);
        fields.add(
          FieldDefinition(
            name: fieldName,
            type: type,
            nullable: isNullable || value == null,
          ),
        );
      }
    }
  }

  String _inferType(dynamic value) {
    if (value == null) return 'dynamic';
    if (value is String) {
      return DateTime.tryParse(value) != null ? 'DateTime' : 'String';
    }
    if (value is int) return 'int';
    if (value is double) return 'double';
    if (value is bool) return 'bool';
    if (value is List) return 'List<dynamic>';
    return 'dynamic';
  }

  String _singularize(String s) {
    if (s.endsWith('ies')) return '${s.substring(0, s.length - 3)}y';
    if (s.endsWith('es')) return s.substring(0, s.length - 2);
    if (s.endsWith('s')) return s.substring(0, s.length - 1);
    return s;
  }
}

class _ValidateCommand extends Command<void> {
  @override
  String get name => 'validate';

  @override
  String get description =>
      'Validate a Zorphy project for common issues (missing generated files, stale output, missing part directives)';

  _ValidateCommand() {
    argParser.addOption(
      'dir',
      abbr: 'd',
      help: 'Project directory to validate (default: current directory)',
    );
    argParser.addMultiOption(
      'source',
      help: 'Additional source directories to scan (default: lib)',
    );
    argParser.addFlag('json', negatable: false, help: 'Output results as JSON');
  }

  @override
  Future<void> run() async {
    final dir = argResults!['dir'] as String? ?? Directory.current.path;
    final extraSources = (argResults!['source'] as List<String>?) ?? [];
    final sourceDirs = ['lib', ...extraSources.where((s) => s != 'lib')];
    final asJson = argResults!['json'] as bool;

    final projectDir = Directory(dir);
    if (!projectDir.existsSync()) {
      if (asJson) {
        final errorOutput = {
          'directory': dir,
          'filesScanned': 0,
          'errorCount': 1,
          'warningCount': 0,
          'infoCount': 0,
          'findings': [
            {
              'message': 'Directory not found: $dir',
              'severity': 'error',
              'filePath': dir,
            },
          ],
        };
        print(const JsonEncoder.withIndent('  ').convert(errorOutput));
      } else {
        print('Error: Directory not found: $dir');
      }
      exit(1);
    }

    final validator = ProjectValidator(projectDir: dir, sourceDirs: sourceDirs);
    final result = validator.validate();

    if (asJson) {
      _printJsonResult(result);
    } else {
      print(result);
    }

    if (result.hasErrors) {
      exit(1);
    }
  }

  void _printJsonResult(ValidationResult result) {
    final findingsJson = result.findings
        .map(
          (f) => {
            'message': f.message,
            'severity': f.severity.name,
            if (f.filePath != null) 'filePath': f.filePath,
            if (f.lineNumber != null) 'lineNumber': f.lineNumber,
            if (f.fixSuggestion != null) 'fixSuggestion': f.fixSuggestion,
          },
        )
        .toList();

    final output = {
      'directory': result.validatedDir,
      'filesScanned': result.filesScanned,
      'errorCount': result.errorCount,
      'warningCount': result.warningCount,
      'infoCount': result.infoCount,
      'findings': findingsJson,
    };

    print(const JsonEncoder.withIndent('  ').convert(output));
  }
}

class _SelfUpdateCommand extends Command<void> {
  @override
  String get name => 'self-update';

  @override
  String get description =>
      'Check for the latest zorphy version and update the CLI in place';

  _SelfUpdateCommand() {
    argParser.addFlag(
      'check',
      abbr: 'c',
      negatable: false,
      help: 'Only check for updates, do not install',
    );
    argParser.addFlag('json', negatable: false, help: 'Output results as JSON');
  }

  @override
  Future<void> run() async {
    final checkOnly = argResults!['check'] as bool;
    final asJson = argResults!['json'] as bool;

    final checker = VersionChecker(currentVersion: packageVersion);

    // Reuse a single checkForUpdate result
    final checkResult = await checker.checkForUpdate();

    if (asJson) {
      final output = <String, dynamic>{
        'currentVersion': checkResult.currentVersion,
        'latestVersion': checkResult.latestVersion,
        'updateAvailable': checkResult.updateAvailable,
        'message': checkResult.message,
      };
      if (!checkOnly && checkResult.updateAvailable) {
        final updateResult = await checker.performUpdateAndVerify();
        output['update'] = {
          'success': updateResult.success,
          'message': updateResult.message,
          if (updateResult.newVersion != null)
            'newVersion': updateResult.newVersion,
        };
        if (!updateResult.success) {
          print(const JsonEncoder.withIndent('  ').convert(output));
          exit(1);
        }
      }
      if (checkResult.latestVersion == null) {
        print(const JsonEncoder.withIndent('  ').convert(output));
        exit(1);
      }
      print(const JsonEncoder.withIndent('  ').convert(output));
      return;
    }

    // Human-readable output
    print(checkResult);

    if (checkResult.latestVersion == null) {
      exit(1);
    }

    if (checkOnly || !checkResult.updateAvailable) {
      if (checkOnly && checkResult.updateAvailable) {
        print('');
        print('Run without --check to perform the update.');
      }
      return;
    }

    print('');
    print('Updating...');
    final updateResult = await checker.performUpdateAndVerify();
    print(updateResult);
    if (!updateResult.success) {
      exit(1);
    }
  }
}

class _DoctorCommand extends Command<void> {
  @override
  String get name => 'doctor';

  @override
  String get description =>
      'Diagnose and fix stale/corrupt generated .zorphy.dart files by deleting them and regenerating cleanly';

  _DoctorCommand() {
    argParser.addOption(
      'dir',
      abbr: 'd',
      help: 'Project directory (default: current directory)',
    );
    argParser.addMultiOption(
      'source',
      help: 'Additional source directories to scan (default: lib)',
    );
    argParser.addFlag(
      'dry-run',
      negatable: false,
      help: 'Preview files to delete without making changes',
    );
    argParser.addFlag('json', negatable: false, help: 'Output results as JSON');
  }

  @override
  Future<void> run() async {
    final dir = argResults!['dir'] as String? ?? Directory.current.path;
    final extraSources = (argResults!['source'] as List<String>?) ?? [];
    final sourceDirs = ['lib', ...extraSources.where((s) => s != 'lib')];
    final dryRun = argResults!['dry-run'] as bool;
    final asJson = argResults!['json'] as bool;

    final projectDir = Directory(dir);
    if (!projectDir.existsSync()) {
      if (asJson) {
        final errorOutput = {
          'projectDir': dir,
          'dryRun': dryRun,
          'deletedCount': 0,
          'deletedFiles': <String>[],
          'regeneratedCount': 0,
          'remainingInvalidTypeFiles': <String>[],
          'health': 'unhealthy',
          'error': 'Directory not found: $dir',
        };
        print(const JsonEncoder.withIndent('  ').convert(errorOutput));
      } else {
        print('Error: Directory not found: $dir');
      }
      exit(1);
    }

    final service = DoctorService(
      projectDir: dir,
      sourceDirs: sourceDirs,
      log: print,
    );
    final result = await service.run(dryRun: dryRun);

    if (asJson) {
      print(const JsonEncoder.withIndent('  ').convert(result.toJson()));
    } else {
      print(result);
    }

    if (result.health == DoctorHealth.unhealthy) {
      exit(1);
    }
  }
}
