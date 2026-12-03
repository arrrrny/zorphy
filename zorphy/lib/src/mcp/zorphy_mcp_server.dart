/// Zorphy v3 MCP server.
///
/// Deliberately NOT exposed over MCP:
///   * `watch` — a blocking file-watch loop that never returns a result;
///   * `self-update` — replaces the running binary mid-session.
///
/// Tool inputs select a zero-preset archetype and declarative identity/variant
/// data. All Dart source emission is delegated to the CLI's code_builder
/// pipeline; this server contains no source-string emitter.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../cli/entity_creator.dart';
import '../cli/models/entity_config.dart';
import '../cli/services/doctor_service.dart';
import '../cli/services/project_validator.dart';
import '../migration/migrate_v3_runner.dart';

const String _version = '3.0.0';

/// Runtime error prefixes stripped from a tool failure message, so a client
/// sees the problem rather than the class that carried it.
/// Default directory scanned by the `list_entities` tool.
const String defaultEntitiesDirectory = 'lib/src/domain/entities';

const String errorPrefixPattern =
    r'^(Bad state|Exception|StateError|ArgumentError|Invalid argument\(s\)): ';

/// Injectable process starter for the `build` tool, so the stdio contract can
/// be exercised in-process without spawning build_runner.
typedef McpProcessRunner =
    Future<Process> Function(String executable, List<String> args);

/// Singleton retained for compatibility with the original server lifecycle.
class SharedResources {
  static SharedResources? _instance;
  static bool _initializing = false;

  SharedResources._();

  static Future<SharedResources> get instance async {
    if (_instance != null) return _instance!;
    while (_initializing) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_instance != null) return _instance!;
    _initializing = true;
    try {
      return _instance = SharedResources._();
    } finally {
      _initializing = false;
    }
  }
}

Future<void> main(List<String> args) async =>
    serveMcp(args, input: stdin, out: stdout, errOut: stderr);

/// Serve the JSON-RPC stdio protocol over [input], writing responses to [out]
/// and diagnostics to [errOut]. The real process passes its own stdio; tests
/// pass in-memory streams.
void serveMcp(
  List<String> args, {
  Stream<List<int>>? input,
  StringSink? out,
  StringSink? errOut,
}) {
  final sink = out ?? stdout;
  final errSink = errOut ?? stderr;
  if (args.contains('--version')) {
    sink.writeln('Zorphy MCP Server v$_version');
    return;
  }

  SharedResources.instance.then((_) {
    errSink.writeln('Zorphy MCP Server v$_version starting...');
  });

  // Serialize request handling. The stdio listener fires an async callback per
  // input line; without serialization a second `tools/call` can run while the
  // first awaits file I/O, so `migrate_v3` could overwrite a getter an
  // `add_field` wrote between the migration's read and write. Chaining every
  // request onto one future makes each tool call atomic with respect to the
  // library files it reads and writes.
  var queue = Future<void>.value();
  (input ?? stdin)
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
        if (line.trim().isEmpty) return;
        queue = queue.then(
          (_) => processLine(line, out: sink, errOut: errSink),
        );
      });
}

/// Handle one JSON-RPC line, writing the encoded response to [out].
Future<void> processLine(
  String line, {
  StringSink? out,
  StringSink? errOut,
}) async {
  final sink = out ?? stdout;
  final errSink = errOut ?? stderr;
  dynamic id;
  try {
    final request = jsonDecode(line);
    if (request is! Map<String, dynamic>) return;
    id = request['id'];
    final response = await handleMcpRequest(request);
    if (id != null) sink.writeln(jsonEncode(response));
  } catch (error, stack) {
    errSink.writeln('Error: $error\n$stack');
    if (id != null) {
      sink.writeln(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': id,
          'error': {'code': -32603, 'message': 'Internal error: $error'},
        }),
      );
    }
  }
}

/// Dispatch one decoded JSON-RPC request to its handler.
Future<Map<String, dynamic>> handleMcpRequest(
  Map<String, dynamic> request, {
  McpProcessRunner? processRunner,
}) async {
  final method = request['method'] as String?;
  final id = request['id'];
  final params = request['params'] as Map<String, dynamic>?;

  switch (method) {
    case 'initialize':
      return _success(id, {
        'protocolVersion': '2024-11-05',
        'serverInfo': {'name': 'zorphy', 'version': _version},
        'capabilities': {'tools': <String, dynamic>{}},
      });
    case 'notifications/initialized':
      return <String, dynamic>{};
    case 'tools/list':
      return _success(id, {'tools': _getTools()});
    case 'tools/call':
      final toolName = params?['name'] as String?;
      final arguments = params?['arguments'] as Map<String, dynamic>?;
      return _success(
        id,
        await _callTool(toolName, arguments, processRunner: processRunner),
      );
    default:
      return _error(id, -32601, 'Method not found: $method');
  }
}

List<Map<String, dynamic>> _getTools() {
  const fieldSchema = {
    'type': 'object',
    'properties': {
      'name': {'type': 'string'},
      'type': {'type': 'string'},
    },
    'required': ['name', 'type'],
  };
  const fieldsSchema = {'type': 'array', 'items': fieldSchema};

  return [
    {
      'name': 'create_entity',
      'description':
          'Create a v3 Zorphy archetype scaffold using code_builder.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'name': {'type': 'string', 'description': 'Class name (PascalCase)'},
          'archetype': {
            'type': 'string',
            'enum': ['entity', 'value', 'union', 'state', 'intent'],
            'default': 'entity',
          },
          'principalKey': {
            'type': 'string',
            'description': 'Entity principal-key field name.',
            'default': 'id',
          },
          'replaySafe': {
            'type': 'boolean',
            'description': 'Required replay-safety decision for intent.',
          },
          'fields': fieldsSchema,
          'variants': {
            'type': 'array',
            'description': 'Union variants as "Variant:field:type" or objects.',
            'items': {
              'oneOf': [
                {'type': 'string'},
                {
                  'type': 'object',
                  'properties': {
                    'name': {'type': 'string'},
                    'fields': fieldsSchema,
                  },
                  'required': ['name'],
                },
              ],
            },
          },
          'extends': {'type': 'string'},
          'outputDir': {'type': 'string'},
          'dryRun': {'type': 'boolean', 'default': false},
        },
        'required': ['name', 'archetype'],
      },
    },
    {
      'name': 'create_enum',
      'description': 'Create a Dart enum.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'values': {
            'type': 'array',
            'items': {'type': 'string'},
          },
          'outputDir': {'type': 'string'},
        },
        'required': ['name', 'values'],
      },
    },
    {
      'name': 'add_field',
      'description': 'Add fields to an existing v3 archetype scaffold.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'fields': fieldsSchema,
          'outputDir': {'type': 'string'},
        },
        'required': ['name', 'fields'],
      },
    },
    {
      'name': 'list_entities',
      'description':
          'List declarations by inspecting v3 archetype annotations.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'directory': {'type': 'string', 'default': defaultEntitiesDirectory},
        },
      },
    },
    {
      'name': 'migrate_v3',
      'description': 'Run the sanctioned v2-to-v3 migrate_v3 codemod.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'apply': {'type': 'boolean', 'default': false},
        },
        'required': ['path'],
      },
    },
    {
      'name': 'new_entity',
      'description': 'Quick-create a minimal v3 entity (CLI: zorphy new).',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'fields': fieldsSchema,
          'outputDir': {'type': 'string'},
        },
        'required': ['name'],
      },
    },
    {
      'name': 'create_entity_from_json',
      'description':
          'Scaffold an archetype from a JSON description (CLI: from-json).',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'path': {'type': 'string', 'description': 'JSON file to read.'},
        },
        'required': ['path'],
      },
    },
    {
      'name': 'build',
      'description': 'Run build_runner over the project (CLI: zorphy build).',
      'inputSchema': {'type': 'object', 'properties': <String, dynamic>{}},
    },
    {
      'name': 'validate',
      'description':
          "Validate the project's v3 declarations (CLI: zorphy validate).",
      'inputSchema': {
        'type': 'object',
        'properties': {
          'directory': {'type': 'string', 'default': '.'},
        },
      },
    },
    {
      'name': 'doctor',
      'description': 'Diagnose stale generated files (CLI: zorphy doctor).',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'directory': {'type': 'string', 'default': '.'},
        },
      },
    },
  ];
}

Future<Map<String, dynamic>> _callTool(
  String? name,
  Map<String, dynamic>? arguments, {
  McpProcessRunner? processRunner,
}) async {
  try {
    switch (name) {
      case 'create_entity':
        return _text(await _createEntity(arguments!));
      case 'create_enum':
        return _text(await _createEnum(arguments!));
      case 'add_field':
        return _text(await _addField(arguments!));
      case 'list_entities':
        // MCP 2024-11-05 makes `tools/call.params.arguments` optional; pass an
        // empty map so `_listEntities` falls back to its default directory.
        return _text(await _listEntities(arguments ?? const {}));
      case 'migrate_v3':
        return _text(await _migrateV3(arguments!));
      case 'new_entity':
        return _text(await _newEntity(arguments!));
      case 'create_entity_from_json':
        return _text(await _createEntityFromJson(arguments!));
      case 'build':
        return _text(
          await _build(arguments ?? const {}, processRunner: processRunner),
        );
      case 'validate':
        return _text(await _validate(arguments ?? const {}));
      case 'doctor':
        return _text(await _doctor(arguments ?? const {}));
      default:
        throw ArgumentError('Unknown tool: $name');
    }
  } catch (error) {
    // A tool failure is a text result, never a dropped connection. Strip the
    // runtime's own prefix so the message names the problem rather than the
    // class that carried it.
    final message = '$error'.replaceFirst(RegExp(errorPrefixPattern), '');
    return {
      'content': [
        {'type': 'text', 'text': 'Error: $message'},
      ],
      'isError': true,
    };
  }
}

Future<String> _createEntity(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final archetype = ZorphyArchetype.values.byName(
    arguments['archetype'] as String,
  );
  final outputDir = arguments['outputDir'] as String?;
  final fields = _fieldDefinitions(arguments['fields']);
  final variants = _variantDefinitions(arguments['variants']);
  final dryRun = arguments['dryRun'] as bool? ?? false;
  final result = await EntityCreator(baseOutputDir: outputDir).create(
    EntityConfig(
      name: name,
      outputDir: outputDir,
      archetype: archetype,
      principalKey: arguments['principalKey'] as String? ?? 'id',
      replaySafe: arguments['replaySafe'] as bool?,
      fields: fields,
      variants: variants,
      extendsInterface: arguments['extends'] as String?,
      dryRun: dryRun,
    ),
  );
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  // A dry run returns the proposed path without writing the file — label it as
  // a preview so a client does not proceed as if the file exists.
  final verb = dryRun ? 'Would create' : 'Created';
  return '$verb ${archetype.name}: ${result.className}\n'
      'Path: ${result.filePath}\n'
      'Fields: ${result.fields.length}';
}

Future<String> _createEnum(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final values = (arguments['values'] as List).cast<String>();
  final outputDir = arguments['outputDir'] as String?;
  final result = await EntityCreator(
    baseOutputDir: outputDir,
  ).createEnum(EnumConfig(name: name, outputDir: outputDir, values: values));
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created enum: ${result.enumName}\nPath: ${result.filePath}';
}

Future<String> _addField(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final fields = _fieldDefinitions(arguments['fields']);
  final outputDir = arguments['outputDir'] as String?;
  final result = await EntityCreator(
    baseOutputDir: outputDir,
  ).addFields(name, fields, outputDir: outputDir);
  if (!result.isSuccess) {
    final reason = result.error ?? 'Unknown Zorphy creation error';
    throw StateError('$reason (entity: $name)');
  }
  return 'Added ${fields.length} field(s) to ${result.className}';
}

Future<String> _listEntities(Map<String, dynamic> arguments) async {
  final directory = Directory(
    arguments['directory'] as String? ?? defaultEntitiesDirectory,
  );
  if (!await directory.exists()) return 'No Zorphy v3 declarations found.';

  const archetypes = {
    'ZorphyEntity',
    'ZorphyValue',
    'ZorphyUnion',
    'ZorphyState',
    'ZorphyIntent',
  };
  final declarations = <String>[];
  await for (final entity in directory.list(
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
      if (declaration is EnumDeclaration) {
        declarations.add('${declaration.namePart.typeName.lexeme} — enum');
        continue;
      }
      if (declaration is! ClassDeclaration) continue;
      for (final annotation in declaration.metadata) {
        if (archetypes.contains(annotation.name.name)) {
          final name = declaration.namePart.typeName.lexeme.replaceAll(
            r'$',
            '',
          );
          declarations.add('$name — ${annotation.toSource()}');
        }
      }
    }
  }
  declarations.sort();
  return declarations.isEmpty
      ? 'No Zorphy v3 declarations found.'
      : 'Zorphy v3 declarations:\n${declarations.join('\n')}';
}

Future<String> _migrateV3(Map<String, dynamic> arguments) async {
  final path = arguments['path'] as String;
  final apply = arguments['apply'] as bool? ?? false;
  final result = await const MigrateV3Runner().run(target: path, apply: apply);
  if (result.exitCode != 0) {
    throw StateError('migrate_v3 exited ${result.exitCode}:\n${result.output}');
  }
  return result.output.isEmpty ? 'migrate_v3 completed.' : result.output;
}

/// Split a comma-separated field list on depth-0 commas only, so a generic
/// type argument (`Map<String, int>`) stays intact. Mirrors the CLI
/// `_CreateCommand._parseFields` so `V:a:String,b:Int` yields two fields here
/// exactly as it does on the CLI (string-variant asymmetry finding).
List<String> _splitFields(String input) {
  var depth = 0;
  final fields = <String>[];
  var current = '';
  for (final char in input.split('')) {
    if (char == '<') depth++;
    if (char == '>') depth--;
    if (char == ',' && depth == 0) {
      if (current.trim().isNotEmpty) fields.add(current.trim());
      current = '';
    } else {
      current += char;
    }
  }
  if (current.trim().isNotEmpty) fields.add(current.trim());
  return fields;
}

List<FieldDefinition> _fieldDefinitions(dynamic rawFields) {
  if (rawFields == null) return const [];
  return (rawFields as List)
      .cast<Map<String, dynamic>>()
      .map((field) => _decodeField(field))
      .toList();
}

/// Decode one object-form field (`{"name": ..., "type": ...}`) into a
/// [FieldDefinition], preserving a trailing `?` on the type as `nullable` so
/// object-form and string-form (`Selected:note:String?`) variants produce the
/// same optional parameter. `FieldNormalizer` strips the `?` from [type] but
/// never sets `nullable`, so the flag must be detected here.
FieldDefinition _decodeField(Map<String, dynamic> field) {
  final name = field['name'] as String;
  final rawType = field['type'] as String;
  final isNullable = rawType.endsWith('?');
  final type = isNullable ? rawType.substring(0, rawType.length - 1) : rawType;
  return FieldDefinition(name: name, type: type, nullable: isNullable);
}

List<UnionVariantDefinition> _variantDefinitions(dynamic rawVariants) {
  if (rawVariants == null) return const [];
  return (rawVariants as List).map((raw) {
    if (raw is String) {
      final separator = raw.indexOf(':');
      if (separator <= 0) {
        throw ArgumentError(
          'Invalid variant "$raw"; expected "Variant:field:type".',
        );
      }
      final fieldSource = raw.substring(separator + 1).trim();
      return UnionVariantDefinition(
        name: raw.substring(0, separator).trim(),
        fields: fieldSource.isEmpty
            ? const []
            : _splitFields(fieldSource).map(FieldDefinition.parse).toList(),
      );
    }
    final variant = raw as Map<String, dynamic>;
    return UnionVariantDefinition(
      name: variant['name'] as String,
      fields: _fieldDefinitions(variant['fields']),
    );
  }).toList();
}

Map<String, dynamic> _text(String text) => {
  'content': [
    {'type': 'text', 'text': text},
  ],
};

Map<String, dynamic> _success(dynamic id, Map<String, dynamic> result) => {
  'jsonrpc': '2.0',
  'id': id,
  'result': result,
};

Map<String, dynamic> _error(dynamic id, int code, String message) => {
  'jsonrpc': '2.0',
  'id': id,
  'error': {'code': code, 'message': message},
};

Future<String> _newEntity(Map<String, dynamic> arguments) async {
  final name = arguments['name'] as String;
  final outputDir = arguments['outputDir'] as String?;
  final fields = _fieldDefinitions(
    (arguments['fields'] as List?)?.cast<Map<String, dynamic>>() ??
        const <Map<String, dynamic>>[],
  );
  // `new` is the quick path: no fields given means a single identity field, so
  // the scaffold is a usable entity rather than an empty one.
  final effective = fields.isEmpty
      ? _fieldDefinitions(const <Map<String, dynamic>>[
          {'name': 'id', 'type': 'String'},
        ])
      : fields;
  final result = await EntityCreator(baseOutputDir: outputDir).create(
    EntityConfig(
      name: name,
      outputDir: outputDir,
      archetype: ZorphyArchetype.entity,
      principalKey: 'id',
      fields: effective,
    ),
  );
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created ${result.className}\n'
      'Path: ${result.filePath}\n'
      'Fields: ${result.fields.length}';
}

Future<String> _createEntityFromJson(Map<String, dynamic> arguments) async {
  final path = arguments['path'] as String;
  final file = File(path);
  if (!file.existsSync()) {
    throw StateError('JSON file not found: $path');
  }
  final decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    throw StateError('Expected a JSON object in $path');
  }
  // The tool schema requires only `path`, so a description without
  // `archetype` is valid input — default it to `entity` (mirroring
  // `new_entity`) instead of surfacing a raw `Null is not a subtype of
  // String` cast error from `_createEntity`.
  final entityArguments = <String, dynamic>{'archetype': 'entity', ...decoded};
  return _createEntity(entityArguments);
}

Future<String> _build(
  Map<String, dynamic> arguments, {
  McpProcessRunner? processRunner,
}) async {
  final process = await (processRunner == null
      ? Process.start('dart', ['run', 'build_runner', 'build'])
      : processRunner('dart', ['run', 'build_runner', 'build']));
  final output = <String>[];
  process.stdout.transform(utf8.decoder).forEach(output.add);
  process.stderr.transform(utf8.decoder).forEach(output.add);
  final exitCode = await process.exitCode;
  // On a failed build the actionable diagnostic (the failing builder, the
  // error) is at the END of build_runner's output, so keep the LAST lines.
  final lines = output
      .join('')
      .trim()
      .split('\n')
      .where((line) => line.isNotEmpty)
      .toList();
  final tail = (lines.length > 5 ? lines.sublist(lines.length - 5) : lines)
      .join('\n');
  if (exitCode != 0) {
    throw StateError('build_runner exited $exitCode:\n$tail');
  }
  return 'Build succeeded.\n$tail';
}

Future<String> _validate(Map<String, dynamic> arguments) async {
  final directory = arguments['directory'] as String? ?? Directory.current.path;
  final result = ProjectValidator(
    projectDir: directory,
    sourceDirs: const ['lib'],
  ).validate();
  if (!result.hasIssues) {
    return 'No problems found (${result.filesScanned} files scanned).';
  }
  final lines = <String>[
    '${result.findings.length} problem(s) in ${result.validatedDir}:',
  ];
  for (final finding in result.findings) {
    final where = finding.filePath == null ? '' : ' (${finding.filePath})';
    lines.add('- [${finding.severity.name}] ${finding.message}$where');
  }
  return lines.join('\n');
}

Future<String> _doctor(Map<String, dynamic> arguments) async {
  final directory = arguments['directory'] as String? ?? Directory.current.path;
  final result = await DoctorService(
    projectDir: directory,
    sourceDirs: const ['lib'],
  ).run(dryRun: true);
  return 'Project: ${result.projectDir}\n'
      'Dart: ${Platform.version}\n'
      'Health: ${result.health.name}\n'
      'Deleted (dry run): ${result.deletedFiles.length}\n'
      'Regenerated: ${result.regeneratedCount}';
}
