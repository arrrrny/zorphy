// The AddField/RemoveField/AddVariant/AddIndex/FromJson command classes of
// entity_commands.dart.
//
// Part of entity_commands.dart; see the facade for the create/new/enum commands.
part of '../entity_commands.dart';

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
  /// the first colon only; metas may contain colons and are handled by
  /// FieldDefinition.parse. Reuses the create command's variant grammar.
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

    final json = jsonDecode(await file.readAsString());
    final name =
        argResults!['name'] as String? ?? p.basenameWithoutExtension(file.path);

    // Infer + generate through the shared engine/pipeline so the CLI and the
    // MCP `create_entity_from_json` (sample mode) produce identical output.
    final result = await FromJsonPipeline.generate(
      sample: json,
      name: name,
      outputDir: argResults!['output'] as String?,
      prefixNested: argResults!['prefix-nested'] as bool,
      generateFilter: argResults!['filter'] as bool,
      dryRun: argResults!['dry-run'] as bool,
    );

    if (result.isSuccess) {
      out.writeln('Created entity: ${result.filePath}');
      return 0;
    } else {
      err.writeln('Error: ${result.error ?? 'Failed to create entity'}');
      return 1;
    }
  }
}
