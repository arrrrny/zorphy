/// The entity-scaffolding commands: `create`, `new`, `enum`, `add-field` and
/// `from-json`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import '../../utils/naming_utils.dart';
import '../entity_creator.dart';
import '../models/entity_config.dart';
import '../utils/field_parser.dart';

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
        for (final raw in argResults!['index-path'] as List<String>)
          IndexDefinition.parsePaths(raw),
      ],
      generateFilter: argResults!['filter'] as bool,
      extendsInterface: argResults!['extends'] as String?,
      explicitSubtypes: argResults!['subtypes'] as List<String>,
      generateSubtypes: argResults!['generate-subs'] as bool,
      dryRun: argResults!['dry-run'] as bool,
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
    argParser.addFlag('filter', help: 'Enable filters');
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<int> run() async {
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

/// `zorphy add-field` — grow an existing entity.
class AddFieldCommand extends Command<int> {
  @override
  String get name => 'add-field';

  @override
  String get description => 'Add field(s) to an existing entity';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  AddFieldCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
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
  Future<int> run() async {
    final fields = (argResults!['field'] as List<String>)
        .expand((f) => parseFieldList(f))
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
      out.writeln('Added ${fields.length} field(s) to ${result.className}');
      return 0;
    } else {
      err.writeln('${result.error}');
      return 1;
    }
  }
}

/// `zorphy remove-field` — remove a field from an existing entity.
///
/// AST-based (issue #1456): removes the exact member by position, recomputes
/// the import block for the remaining getters (pruning only resolver-owned
/// imports, never third-party `package:` imports), and formats.
class RemoveFieldCommand extends Command<int> {
  @override
  String get name => 'remove-field';

  @override
  String get description => 'Remove a field from an existing entity';

  final StringSink out;
  final StringSink err;

  RemoveFieldCommand({StringSink? output, StringSink? errorOutput})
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
      'field',
      abbr: 'f',
      mandatory: true,
      help: 'Field name to remove',
    );
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<int> run() async {
    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    final result = await creator.removeField(
      argResults!['name'] as String,
      argResults!['field'] as String,
      outputDir: argResults!['output'] as String?,
      dryRun: argResults!['dry-run'] as bool,
    );

    if (result.isSuccess) {
      out.writeln(
        'Removed field ${argResults!['field']} from ${result.className}',
      );
      return 0;
    } else {
      err.writeln(result.error);
      return 1;
    }
  }
}

/// `zorphy add-variant` — add a variant to an existing union (issue #1456).
///
/// Appends the variant class and its redirecting factory using the same
/// generator path `create --variant` uses.
class AddVariantCommand extends Command<int> {
  @override
  String get name => 'add-variant';

  @override
  String get description => 'Add a variant to an existing union';

  final StringSink out;
  final StringSink err;

  AddVariantCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption('name', abbr: 'n', mandatory: true, help: 'Union name');
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addMultiOption(
      'variant',
      splitCommas: false,
      help: 'Variant: "Name:field:type" (repeatable)',
    );
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<int> run() async {
    final variants = (argResults!['variant'] as List<String>)
        .map(_parseVariant)
        .toList();
    if (variants.isEmpty) {
      err.writeln('Error: at least one --variant is required');
      return 2;
    }

    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    // addVariant appends one variant; run per variant so a partial failure
    // leaves the earlier ones applied (each is atomic on its own).
    var failed = false;
    for (final variant in variants) {
      final result = await creator.addVariant(
        argResults!['name'] as String,
        variant,
        outputDir: argResults!['output'] as String?,
        dryRun: argResults!['dry-run'] as bool,
      );
      if (!result.isSuccess) {
        err.writeln(result.error);
        failed = true;
        break;
      }
      out.writeln('Added variant ${variant.className} to ${result.className}');
    }
    return failed ? 1 : 0;
  }

  /// Parses one "Name:field:type[:field:type...]" variant spec, splitting at
  /// the first colon only (the field list may contain colons in types? no —
  /// types use ':' only in the meta, so the first colon separates name from
  /// fields; the meta's ':' is inside a field, which parseFieldList/FieldDefinition
  /// handle). Reuses the create command's variant grammar.
  UnionVariantDefinition _parseVariant(String input) {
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
  }
}

/// `zorphy add-index` — add an `@ZorphyIndex` annotation to an existing
/// entity (issue #1456).
class AddIndexCommand extends Command<int> {
  @override
  String get name => 'add-index';

  @override
  String get description => 'Add an @ZorphyIndex to an existing entity';

  final StringSink out;
  final StringSink err;

  AddIndexCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
    argParser.addOption(
      'name',
      abbr: 'n',
      mandatory: true,
      help: 'Entity name',
    );
    argParser.addOption('output', abbr: 'o', help: 'Output directory');
    argParser.addMultiOption(
      'index',
      splitCommas: false,
      help: 'Index components: "field[,field...]" with an optional ":unique"',
    );
    argParser.addMultiOption(
      'index-path',
      splitCommas: false,
      help: 'Nested path components: "a.b,c.d" with an optional ":unique"',
    );
    argParser.addFlag('dry-run', help: 'Preview without writing');
  }

  @override
  Future<int> run() async {
    final indexes = <IndexDefinition>[
      for (final raw in argResults!['index'] as List<String>)
        IndexDefinition.parse(raw),
      for (final raw in argResults!['index-path'] as List<String>)
        IndexDefinition.parsePaths(raw),
    ];
    if (indexes.isEmpty) {
      err.writeln('Error: at least one --index/--index-path is required');
      return 2;
    }

    final creator = EntityCreator(
      baseOutputDir: argResults!['output'] as String?,
    );
    var failed = false;
    for (final index in indexes) {
      final result = await creator.addIndex(
        argResults!['name'] as String,
        index,
        outputDir: argResults!['output'] as String?,
        dryRun: argResults!['dry-run'] as bool,
      );
      if (!result.isSuccess) {
        err.writeln(result.error);
        failed = true;
        break;
      }
      out.writeln('Added index $index to ${result.className}');
    }
    return failed ? 1 : 0;
  }
}

/// `zorphy from-json` — scaffold an entity from a JSON file.
class FromJsonCommand extends Command<int> {
  @override
  String get name => 'from-json';

  @override
  String get description => 'Create entity from JSON file';

  // Injectable output sinks (stdout/stderr by default).
  final StringSink out;
  final StringSink err;

  FromJsonCommand({StringSink? output, StringSink? errorOutput})
    : out = output ?? stdout,
      err = errorOutput ?? stderr {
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
  Future<int> run() async {
    if (argResults!.rest.isEmpty) {
      err.writeln('Error: JSON file path required');
      return 2;
    }

    final file = File(argResults!.rest.first);
    if (!await file.exists()) {
      err.writeln('Error: File not found: ${file.path}');
      return 1;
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

    // Generate every nested entity the root (and its descendants) references
    // before the root, so the root's imports resolve to real files (#1385).
    // A nested failure aborts before the root is emitted: the root would
    // otherwise import missing files while exiting 0 (#1389).
    for (final entry in nested) {
      final code = await _generateNestedTree(
        creator,
        entry['json'] as Map<String, dynamic>,
        entry['name'] as String,
        outputDir: argResults!['output'] as String?,
        prefixNested: argResults!['prefix-nested'] as bool,
        generateFilter: argResults!['filter'] as bool,
        dryRun: argResults!['dry-run'] as bool,
      );
      if (code != 0) return code;
    }

    final result = await creator.create(config);

    if (result.isSuccess) {
      out.writeln('Created entity: ${result.filePath}');
      return 0;
    } else {
      err.writeln('${result.error}');
      return 1;
    }
  }

  /// Generates [name] and, recursively, every nested object / object-array
  /// entity reachable from [json], each written as
  /// `<outputDir>/<snakeName>/<snakeName>.dart` — the files the referencing
  /// entity imports (#1385).
  Future<int> _generateNestedTree(
    EntityCreator creator,
    Map<String, dynamic> json,
    String name, {
    required String? outputDir,
    required bool prefixNested,
    required bool generateFilter,
    required bool dryRun,
  }) async {
    final fields = <FieldDefinition>[];
    final children = <Map<String, dynamic>>[];
    _parseJsonFields(json, fields, children, prefix: name);

    final result = await creator.create(
      EntityConfig(
        name: name,
        outputDir: outputDir,
        fields: fields,
        generateFilter: generateFilter,
        prefixNested: prefixNested,
        dryRun: dryRun,
      ),
    );

    if (!result.isSuccess) {
      err.writeln(result.error);
      return 1;
    }

    for (final child in children) {
      final code = await _generateNestedTree(
        creator,
        child['json'] as Map<String, dynamic>,
        child['name'] as String,
        outputDir: outputDir,
        prefixNested: prefixNested,
        generateFilter: generateFilter,
        dryRun: dryRun,
      );
      if (code != 0) return code;
    }
    return 0;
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
        // A null JSON value has no concrete type. Emit `Object?` rather than
        // `dynamic`: the build_runner builder re-emits a `dynamic` field as
        // `dynamic?` in the generated part, an `unnecessary_question_mark`
        // that fails the clean-build acceptance (#1385). `Object?` is an
        // allowed inference for null and stays clean through the builder.
        // Non-null values keep their inferred kind; a non-null `dynamic` (not
        // reachable from JSON) is not marked nullable.
        final isNull = value == null;
        final resolvedType = isNull ? 'Object' : type;
        final nullable = isNullable || isNull;
        fields.add(
          FieldDefinition(
            name: fieldName,
            type: resolvedType,
            nullable: nullable,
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
