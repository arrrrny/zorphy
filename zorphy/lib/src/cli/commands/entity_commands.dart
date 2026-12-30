/// The entity-scaffolding commands: `create`, `new`, `enum`, `add-field` and
/// `from-json`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import '../../json_to_entity/from_json_pipeline.dart';
import '../entity_creator.dart';
import '../models/entity_config.dart';
import '../utils/field_parser.dart';

part 'entity_commands/mutating_commands.dart';

/// `zorphy create` — scaffold a v3 archetype with fields.
class CreateCommand extends Command<int> {
  @override
  String get name => 'create';

  @override
  String get description => 'Create a new Zorphy entity with fields';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  CreateCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption(
      'name',
      abbr: 'n',
      mandatory: true,
      help: 'Entity name',
    );
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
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
      'type-param',
      splitCommas: false,
      help:
          'Generic type-parameter name on the entity, emitted on the '
          'generated class declaration (repeatable, e.g. --type-param T '
          '--type-param U)',
    );
    argParser.addMultiOption(
      'index-path',
      splitCommas: false,
      help:
          'Declare a nested-path @ZorphyIndex.path over dotted getter chains '
          '(e.g. --index-path current.observedAtMillis or '
          '--index-path a.b,c.d:unique); repeatable',
    );
    argParser.addOption(
      'discriminator',
      help:
          'The polymorphic discriminator wire field for the archetype '
          '(default "kind"); emitted when set',
    );
    argParser.addOption(
      'schema-version',
      help: '@ZorphyEntity(schemaVersion: …) (default 1); emitted when set',
    );
    argParser.addOption(
      'migrate-wire-name',
      help:
          '@ZorphyEntity(migrateWireName: #fn) naming the top-level upcaster '
          'Symbol',
    );
    argParser.addOption(
      'intent-name',
      help: '@ZorphyIntent(name: …) the durable intent identity name',
    );
    argParser.addMultiOption(
      'intent-identity',
      splitCommas: false,
      help:
          'The @ZorphyIntent(identity: [#a, #b]) durable-identity component '
          'field names; repeatable',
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
  Future<int> run() async {
    final name = argResults!['name'] as String;
    final output = argResults!['output'] as String?;
    final fields = (argResults!['field'] as List<String>)
        .expand((f) => parseFieldList(f))
        .map((f) => FieldDefinition.parse(f))
        .toList();

    final config = EntityConfig(
      name: name,
      outputDir: output,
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
        for (final raw in argResults!['index-path'] as List<String>)
          IndexDefinition.parsePaths(raw),
      ],
      extendsInterface: argResults!['extends'] as String?,
      explicitSubtypes: argResults!['subtypes'] as List<String>,
      generateSubtypes: argResults!['generate-subs'] as bool,
      dryRun: argResults!['dry-run'] as bool,
      typeParams: _parseTypeParams(argResults!['type-param'] as List<String>),
      discriminator: argResults!['discriminator'] as String?,
      schemaVersion: _parseSchemaVersion(
        argResults!['schema-version'] as String?,
      ),
      migrateWireName: argResults!['migrate-wire-name'] as String?,
      intentName: argResults!['intent-name'] as String?,
      intentIdentity: _flattenNames(
        argResults!['intent-identity'] as List<String>?,
      ),
    );

    final creator = EntityCreator(baseOutputDir: output);
    final result = await creator.create(config);

    if (result.isSuccess) {
      out.writeln('Created entity: ${result.filePath}');
      out.writeln('');
      out.writeln('Next steps:');
      out.writeln('  1. Run: dart run build_runner build');
      out.writeln('  2. Import and use your ${config.className} class');
      return 0;
    } else {
      err.writeln('${result.error}');
      return 1;
    }
  }

  /// Flattens a repeatable `--option` value list into individual names, so a
  /// single occurrence with comma-separated members (`--intent-identity
  /// target,refreshKey`) yields one entry per component.
  List<String>? _flattenNames(List<String>? groups) {
    if (groups == null) return null;
    final flattened = <String>[
      for (final group in groups)
        for (final part in group.split(',')) part.trim(),
    ].where((name) => name.isNotEmpty).toList();
    return flattened.isEmpty ? null : flattened;
  }

  /// Parses `--schema-version`, rejecting a non-integer instead of silently
  /// passing null (which would drop the scaffold's schemaVersion).
  int? _parseSchemaVersion(String? raw) {
    if (raw == null) return null;
    final parsed = int.tryParse(raw.trim());
    if (parsed == null) {
      throw ArgumentError(
        'Invalid --schema-version "$raw": expected an integer',
      );
    }
    if (parsed < 1) {
      throw ArgumentError(
        'Invalid --schema-version "$raw": expected a positive integer',
      );
    }
    return parsed;
  }

  /// Parses and validates `--type-param` values into the entity's
  /// type-parameter list (issue #1503). Each name must be a non-empty Dart
  /// identifier that is not a reserved word; a repeat preserves order.
  List<String> _parseTypeParams(List<String> inputs) {
    final parsed = <String>[];
    final seen = <String>{};
    for (final raw in inputs) {
      final name = raw.trim();
      if (!_isTypeName(name)) {
        throw ArgumentError(
          'Invalid --type-param "$raw": expected a Dart identifier that is '
          'not a reserved word (e.g. T, U, Item).',
        );
      }
      if (!seen.add(name)) {
        throw ArgumentError(
          'Duplicate --type-param "$name" — declare each type parameter once.',
        );
      }
      parsed.add(name);
    }
    return parsed;
  }

  /// Whether [name] is a usable type-parameter name: a Dart identifier that
  /// is not a reserved word.
  bool _isTypeName(String name) {
    if (name.isEmpty) return false;
    if (!RegExp(r'^[a-zA-Z_$][a-zA-Z0-9_$]*$').hasMatch(name)) return false;
    return !_reservedWords.contains(name);
  }

  static const _reservedWords = <String>{
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'covariant',
    'default',
    'deferred',
    'do',
    'double',
    'else',
    'enum',
    'export',
    'extends',
    'extension',
    'external',
    'factory',
    'false',
    'final',
    'finally',
    'float',
    'for',
    'Function',
    'get',
    'if',
    'implements',
    'import',
    'in',
    'int',
    'interface',
    'is',
    'late',
    'library',
    'long',
    'main',
    'mixin',
    'new',
    'null',
    'on',
    'operator',
    'part',
    'required',
    'rethrow',
    'return',
    'run',
    'sealed',
    'set',
    'show',
    'static',
    'super',
    'switch',
    'sync',
    'this',
    'throw',
    'true',
    'try',
    'typedef',
    'var',
    'void',
    'while',
    'with',
    'yield',
  };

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
            : parseFieldList(fieldSource).map(FieldDefinition.parse).toList(),
      );
    }).toList();
  }
}

/// `zorphy new` — quick-create a simple entity.
class NewCommand extends Command<int> {
  @override
  String get name => 'new';

  @override
  String get description => 'Quick-create a simple entity';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  NewCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption(
      'name',
      abbr: 'n',
      mandatory: true,
      help: 'Entity name',
    );
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<int> run() async {
    final config = EntityConfig(
      name: argResults!['name'] as String,
      outputDir: argResults!['output'] as String?,
      dryRun: argResults!['dry-run'] as bool,
    );

    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    final result = await creator.create(config);

    if (result.isSuccess) {
      out.writeln('Created entity: ${result.filePath}');
      return 0;
    } else {
      err.writeln('${result.error}');
      return 1;
    }
  }
}

/// `zorphy enum` — create an enum.
class EnumCommand extends Command<int> {
  @override
  String get name => 'enum';

  @override
  String get description => 'Create a new enum';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  EnumCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption('name', abbr: 'n', mandatory: true, help: 'Enum name');
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addMultiOption('value', help: 'Enum values');
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<int> run() async {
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
      out.writeln('Created enum: ${result.filePath}');
      return 0;
    } else {
      err.writeln('${result.error}');
      return 1;
    }
  }
}
