/// Zorphy v3 MCP server.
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
import '../migration/migrate_v3_runner.dart';

const String _version = '3.0.0';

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

Future<void> main(List<String> args) async {
  if (args.contains('--version')) {
    stdout.writeln('Zorphy MCP Server v$_version');
    return;
  }

  await SharedResources.instance;
  stderr.writeln('Zorphy MCP Server v$_version starting...');

  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((
    line,
  ) async {
    if (line.trim().isEmpty) return;

    dynamic id;
    try {
      final request = jsonDecode(line);
      if (request is! Map<String, dynamic>) return;
      id = request['id'];
      final response = await _handleRequest(request);
      if (id != null) stdout.writeln(jsonEncode(response));
    } catch (error, stack) {
      stderr.writeln('Error: $error\n$stack');
      if (id != null) {
        stdout.writeln(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': id,
            'error': {'code': -32603, 'message': 'Internal error: $error'},
          }),
        );
      }
    }
  });
}

Future<Map<String, dynamic>> _handleRequest(
  Map<String, dynamic> request,
) async {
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
      return _success(id, await _callTool(toolName, arguments));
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
          'directory': {'type': 'string', 'default': 'lib/src/domain/entities'},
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
  ];
}

Future<Map<String, dynamic>> _callTool(
  String? name,
  Map<String, dynamic>? arguments,
) async {
  try {
    switch (name) {
      case 'create_entity':
        return _text(await _createEntity(arguments!));
      case 'create_enum':
        return _text(await _createEnum(arguments!));
      case 'add_field':
        return _text(await _addField(arguments!));
      case 'list_entities':
        return _text(await _listEntities(arguments!));
      case 'migrate_v3':
        return _text(await _migrateV3(arguments!));
      default:
        throw ArgumentError('Unknown tool: $name');
    }
  } catch (error) {
    return {
      'content': [
        {'type': 'text', 'text': 'Error: $error'},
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
      dryRun: arguments['dryRun'] as bool? ?? false,
    ),
  );
  if (!result.isSuccess) {
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Created ${archetype.name}: ${result.className}\n'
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
    throw StateError(result.error ?? 'Unknown Zorphy creation error');
  }
  return 'Added ${fields.length} field(s) to ${result.className}';
}

Future<String> _listEntities(Map<String, dynamic> arguments) async {
  final directory = Directory(
    arguments['directory'] as String? ?? 'lib/src/domain/entities',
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
  await for (final entity in directory.list(recursive: true)) {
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

List<FieldDefinition> _fieldDefinitions(dynamic rawFields) {
  if (rawFields == null) return const [];
  return (rawFields as List)
      .cast<Map<String, dynamic>>()
      .map(
        (field) => FieldDefinition(
          name: field['name'] as String,
          type: field['type'] as String,
        ),
      )
      .toList();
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
            : [FieldDefinition.parse(fieldSource)],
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
