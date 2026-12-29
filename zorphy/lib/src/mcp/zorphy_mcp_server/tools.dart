part of '../zorphy_mcp_server.dart';

@visibleForTesting
List<Map<String, dynamic>> getTools() {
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
          // Parity with the CLI `create` flags: `--index`, `--subtypes` and
          // `--generate-subs`. The `archetype` conflict (a `default` on a
          // required field) is resolved by making it optional with the same
          // default the CLI and `_createEntity` use.
          'indexes': {
            'type': 'array',
            'description': 'Indexes as "field[,field...][:unique]", e.g. sellerId,channel:unique.',
            'items': {'type': 'string'},
          },
          'subtypes': {
            'type': 'array',
            'description': 'Explicit subtype names.',
            'items': {'type': 'string'},
          },
          'generateSubtypes': {'type': 'boolean', 'default': false},
        },
        'required': ['name'],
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
          'dryRun': {'type': 'boolean', 'default': false},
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
          'dryRun': {'type': 'boolean', 'default': false},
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
          // Descriptor mode (a JSON with a `fields` array) is used as-is,
          // backward-compatible. Sample mode (no `fields` array) infers the
          // entity schema from the sample instance through the shared engine —
          // identical to the CLI's from-json (#1457).
          'Scaffold an archetype from a JSON file. A descriptor '
          '(name/archetype/fields) is used as-is; otherwise the file is a '
          'JSON sample instance and its fields are inferred (CLI: from-json).',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'path': {'type': 'string', 'description': 'JSON file to read.'},
          'prefixNested': {
            'type': 'boolean',
            'default': true,
            'description':
                'Prefix nested entity names with the parent path (default '
                'true); false emits bare nested names (CLI: --no-prefix-nested).',
          },
        },
        'required': ['path'],
      },
    },
    {
      'name': 'build',
      'description': 'Run build_runner over the project (CLI: zorphy build).',
      'inputSchema': {
        'type': 'object',
        'properties': {
          // Parity with the CLI `build --clean` flag: run `build_runner
          // clean` before `build`.
          'clean': {'type': 'boolean', 'default': false},
        },
      },
    },
    {
      'name': 'validate',
      'description':
          "Validate the project's v3 declarations (CLI: zorphy validate).",
      'inputSchema': {
        'type': 'object',
        'properties': {
          'directory': {'type': 'string', 'default': '.'},
          // Parity with the CLI `validate --source` (default: lib).
          'sourceDirs': {
            'type': 'array',
            'description': 'Source directories to scan (default: lib).',
            'items': {'type': 'string'},
          },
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
          // Parity with the CLI `doctor --dry-run` (default: repair).
          'dryRun': {'type': 'boolean', 'default': false},
        },
      },
    },
  ];
}
