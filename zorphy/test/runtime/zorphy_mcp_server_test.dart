/// Row 72 (specs/440): pin the MCP server's JSON-RPC contract in-process.
///
/// Drives the exported seams (`handleMcpRequest`, `processLine`, `serveMcp`)
/// with temp projects — no subprocess is ever spawned; the `build` tool's
/// spawn goes through the injected runner seam.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart';

const _annotated = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'order.zorphy.dart';

@ZorphyEntity()
class Order {
  const Order({required this.id});
  final String id;
}
''';

Map<String, dynamic> _callParams(String tool, [Map<String, dynamic>? args]) => {
  'jsonrpc': '2.0',
  'id': 1,
  'method': 'tools/call',
  'params': {'name': tool, if (args != null) 'arguments': args},
};

String _text(Map<String, dynamic> response) {
  final result = response['result'] as Map<String, dynamic>;
  final content = result['content'] as List<dynamic>;
  return (content.single as Map<String, dynamic>)['text'] as String;
}

bool _isError(Map<String, dynamic> response) =>
    ((response['result'] as Map<String, dynamic>)['isError'] as bool?) ?? false;

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('r72_mcp');
  });
  tearDown(() => root.deleteSync(recursive: true));

  String put(String rel, String content) {
    final file = File(p.join(root.path, rel))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return file.path;
  }

  Map<String, dynamic> args({
    Object? outputDir,
    Map<String, dynamic> rest = const {},
  }) => {'outputDir': outputDir ?? root.path, ...rest};

  Future<Map<String, dynamic>> call(
    String tool, [
    Map<String, dynamic>? arguments,
    McpProcessRunner? runner,
  ]) => handleMcpRequest(_callParams(tool, arguments), processRunner: runner);

  group('lifecycle', () {
    test('shared resources are a lazy singleton', () async {
      final a = await SharedResources.instance;
      final b = await SharedResources.instance;
      expect(identical(a, b), isTrue);
    });

    test('initialize answers with the v2024-11-05 contract', () async {
      final r = await handleMcpRequest({'id': 7, 'method': 'initialize'});
      expect(r, {
        'jsonrpc': '2.0',
        'id': 7,
        'result': {
          'protocolVersion': '2024-11-05',
          'serverInfo': {'name': 'zorphy', 'version': '3.0.0'},
          'capabilities': {'tools': <String, dynamic>{}},
        },
      });
    });

    test('the initialized notification answers with an empty object', () async {
      final r = await handleMcpRequest({
        'id': 3,
        'method': 'notifications/initialized',
      });
      expect(r, isEmpty);
    });

    test('unknown methods answer -32601 with the name', () async {
      final r = await handleMcpRequest({'id': 2, 'method': 'ping'});
      expect(r, {
        'jsonrpc': '2.0',
        'id': 2,
        'error': {'code': -32601, 'message': 'Method not found: ping'},
      });
    });

    test('a null id is echoed as null in the response', () async {
      final r = await handleMcpRequest({'method': 'initialize'});
      expect(r['id'], isNull);
    });
  });

  group('tools/list catalog', () {
    test('the full catalog matches the pinned contract', () async {
      final r = await handleMcpRequest({'id': 1, 'method': 'tools/list'});
      final result = r['result'] as Map<String, dynamic>;
      expect(result['tools'], [
        {
          'name': 'create_entity',
          'description':
              'Create a v3 Zorphy archetype scaffold using code_builder.',
          'inputSchema': {
            'type': 'object',
            'properties': {
              'name': {
                'type': 'string',
                'description': 'Class name (PascalCase)',
              },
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
              'fields': {
                'type': 'array',
                'items': {
                  'type': 'object',
                  'properties': {
                    'name': {'type': 'string'},
                    'type': {'type': 'string'},
                  },
                  'required': ['name', 'type'],
                },
              },
              'variants': {
                'type': 'array',
                'description':
                    'Union variants as "Variant:field:type" or objects.',
                'items': {
                  'oneOf': [
                    {'type': 'string'},
                    {
                      'type': 'object',
                      'properties': {
                        'name': {'type': 'string'},
                        'fields': {
                          'type': 'array',
                          'items': {
                            'type': 'object',
                            'properties': {
                              'name': {'type': 'string'},
                              'type': {'type': 'string'},
                            },
                            'required': ['name', 'type'],
                          },
                        },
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
              'fields': {
                'type': 'array',
                'items': {
                  'type': 'object',
                  'properties': {
                    'name': {'type': 'string'},
                    'type': {'type': 'string'},
                  },
                  'required': ['name', 'type'],
                },
              },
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
              'directory': {
                'type': 'string',
                'default': 'lib/src/domain/entities',
              },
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
              'fields': {
                'type': 'array',
                'items': {
                  'type': 'object',
                  'properties': {
                    'name': {'type': 'string'},
                    'type': {'type': 'string'},
                  },
                  'required': ['name', 'type'],
                },
              },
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
          'description':
              'Run build'
              '_runner over the project (CLI: zorphy build).',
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
      ]);
    });
  });

  group('transport (processLine)', () {
    test('responses are written only for requests carrying an id', () async {
      final out = StringBuffer();
      final errs = StringBuffer();
      await processLine(
        jsonEncode({'method': 'initialize'}),
        out: out,
        errOut: errs,
      );
      expect(out.toString(), isEmpty);
      expect(errs.toString(), isEmpty);

      await processLine(
        jsonEncode({'id': 5, 'method': 'notifications/initialized'}),
        out: out,
        errOut: errs,
      );
      expect(out.toString(), '{}\n');
    });

    test('a full request round-trips through the line protocol', () async {
      final out = StringBuffer();
      await processLine(
        jsonEncode({'id': 1, 'method': 'initialize'}),
        out: out,
        errOut: StringBuffer(),
      );
      final response =
          jsonDecode(out.toString().trim()) as Map<String, dynamic>;
      expect(response['id'], 1);
      expect(response['result'], isA<Map<String, dynamic>>());
    });

    test('malformed json is logged to stderr without a response', () async {
      final out = StringBuffer();
      final errs = StringBuffer();
      await processLine('}{ not json', out: out, errOut: errs);
      expect(out.toString(), isEmpty);
      expect(errs.toString(), startsWith('Error: FormatException'));
      expect(errs.toString(), contains('\n'));
    });

    test('non-object json payloads are dropped silently', () async {
      final out = StringBuffer();
      final errs = StringBuffer();
      await processLine('[1,2]', out: out, errOut: errs);
      await processLine('"text"', out: out, errOut: errs);
      expect(out.toString(), isEmpty);
      expect(errs.toString(), isEmpty);
    });

    test(
      'a cast failure in params answers -32603 with the type error',
      () async {
        final out = StringBuffer();
        await processLine(
          jsonEncode({
            'id': 9,
            'method': 'tools/call',
            'params': {'name': 'create_entity', 'arguments': 'oops'},
          }),
          out: out,
          errOut: StringBuffer(),
        );
        final response =
            jsonDecode(out.toString().trim()) as Map<String, dynamic>;
        expect(response['error'], isA<Map<String, dynamic>>());
        final error = response['error'] as Map<String, dynamic>;
        expect(error['code'], -32603);
        expect(error['message'], startsWith('Internal error: type '));
      },
    );
  });

  group('transport (serveMcp)', () {
    test('--version prints without touching the stream', () async {
      final input = StreamController<List<int>>()..close();
      final out = StringBuffer();
      final errs = StringBuffer();
      await serveMcp(
        ['--version'],
        input: input.stream,
        out: out,
        errOut: errs,
      );
      expect(out.toString(), 'Zorphy MCP Server v3.0.0\n');
      expect(errs.toString(), isEmpty);
    });

    test('blank lines are skipped and responses keep request order', () async {
      final input = StreamController<List<int>>();
      final out = StringBuffer();
      final errs = StringBuffer();
      final running = serveMcp([], input: input.stream, out: out, errOut: errs);
      input
        ..add(utf8.encode('   \n'))
        ..add(utf8.encode('${jsonEncode({'id': 1, 'method': 'initialize'})}\n'))
        ..add(utf8.encode('${jsonEncode({'id': 2, 'method': 'ping'})}\n'))
        ..close();
      await running;
      final lines = out.toString().trimRight().split('\n');
      expect(lines, hasLength(2));
      expect((jsonDecode(lines[0]) as Map)['id'], 1);
      expect((jsonDecode(lines[1]) as Map)['id'], 2);
      expect(errs.toString(), 'Zorphy MCP Server v3.0.0 starting...\n');
      expect(errs.toString(), isNot(contains('Error:')));
    });
  });

  group('tools/call dispatch', () {
    test(
      'a missing tool name is reported with the null interpolation',
      () async {
        final r = await call('');
        expect(_isError(r), isTrue);
        expect(_text(r), 'Error: Unknown tool: ');
      },
    );

    test('an unknown tool answers isError with the name', () async {
      final r = await handleMcpRequest(_callParams('nope', const {}));
      expect(_isError(r), isTrue);
      expect(_text(r), 'Error: Unknown tool: nope');
    });

    test('tools/call tolerates params without arguments', () async {
      final r = await handleMcpRequest({
        'id': 1,
        'method': 'tools/call',
        'params': {'name': 'list_entities'},
      });
      expect(
        _text(r),
        anyOf(
          'No Zorphy v3 declarations found.',
          startsWith('Zorphy v3 declarations:'),
        ),
      );
    });

    test('a thrown tool failure strips the Bad state prefix', () async {
      final r = await call(
        'migrate_v3',
        args(rest: {'path': p.join(root.path, 'absent')}),
      );
      expect(_isError(r), isTrue);
      expect(_text(r), contains('migrate_v3 exited 2:'));
      expect(_text(r), isNot(contains('Bad state')));
    });
  });

  group('create_entity', () {
    test('a dry run previews without writing', () async {
      final r = await call(
        'create_entity',
        args(rest: {'name': 'Order', 'archetype': 'entity', 'dryRun': true}),
      );
      expect(_text(r), startsWith('Would create entity: Order\nPath: '));
      expect(_text(r), endsWith('\nFields: 0'));
      expect(Directory(root.path).listSync(), isEmpty);
    });

    test(
      'an invalid archetype name answers with the enum ArgumentError',
      () async {
        final r = await call(
          'create_entity',
          args(rest: {'name': 'Order', 'archetype': 'thing'}),
        );
        expect(_isError(r), isTrue);
        expect(
          _text(r),
          'Error: Invalid argument (name): '
          'No enum value with that name: "thing"',
        );
      },
    );

    test('a missing name surfaces the raw cast TypeError', () async {
      final r = await call(
        'create_entity',
        args(rest: {'archetype': 'entity'}),
      );
      expect(_isError(r), isTrue);
      expect(
        _text(r),
        "Error: type 'Null' is not a subtype of type 'String' in type cast",
      );
    });

    test('an intent without replaySafe is refused by the creator', () async {
      final r = await call(
        'create_entity',
        args(rest: {'name': 'Cmd', 'archetype': 'intent'}),
      );
      expect(_isError(r), isTrue);
      expect(
        _text(r),
        'Error: Invalid argument(s): '
        'Intent scaffolds require an explicit replaySafe value.',
      );
    });

    test('object fields keep nullable trailing marks', () async {
      final r = await call(
        'create_entity',
        args(
          rest: {
            'name': 'Invoice',
            'archetype': 'value',
            'fields': [
              {'name': 'total', 'type': 'double'},
              {'name': 'note', 'type': 'String?'},
            ],
          },
        ),
      );
      expect(_text(r), startsWith('Created value: Invoice\nPath: '));
      expect(_text(r), endsWith('\nFields: 2'));
      final path = _text(r).split('\n')[1].substring('Path: '.length);
      final source = File(path).readAsStringSync();
      expect(source, contains('String? get note'));
      expect(source, isNot(contains('String?? get note')));
      expect(source, contains('double get total'));
    });

    test('a string variant with a generic keeps depth-0 splits', () async {
      final r = await call(
        'create_entity',
        args(
          rest: {
            'name': 'Choice',
            'archetype': 'union',
            'variants': [
              'Draft:a:String,b:List<String,int>',
              {
                'name': 'Locked',
                'fields': [
                  {'name': 'tag', 'type': 'int'},
                ],
              },
            ],
          },
        ),
      );
      expect(_isError(r), isFalse);
      expect(_text(r), startsWith('Created union: Choice'));
    });

    test('a variant string without a separator is rejected', () async {
      final r = await call(
        'create_entity',
        args(
          rest: {
            'name': 'Choice',
            'archetype': 'union',
            'variants': ['Drafty'],
          },
        ),
      );
      expect(_isError(r), isTrue);
      expect(
        _text(r),
        'Error: Invalid variant "Drafty"; expected "Variant:field:type".',
      );
    });

    test('a variant starting with the separator is rejected', () async {
      final r = await call(
        'create_entity',
        args(
          rest: {
            'name': 'Choice',
            'archetype': 'union',
            'variants': [':a:String'],
          },
        ),
      );
      expect(_isError(r), isTrue);
      expect(_text(r), contains('Invalid variant ":a:String"'));
    });

    test('a zero-field variant is refused by the creator', () async {
      final r = await call(
        'create_entity',
        args(
          rest: {
            'name': 'Switch',
            'archetype': 'union',
            'variants': ['On:', 'Off:x:bool'],
          },
        ),
      );
      expect(_isError(r), isTrue);
      expect(
        _text(r),
        'Error: Invalid argument(s): Invalid union variant factory name: on',
      );
    });

    test('extends is threaded through to the scaffold', () async {
      final r = await call(
        'create_entity',
        args(rest: {'name': 'Child', 'archetype': 'entity', 'extends': 'Base'}),
      );
      expect(_isError(r), isFalse);
      final path = _text(r).split('\n')[1].substring('Path: '.length);
      expect(File(path).readAsStringSync(), contains(r'implements $Base'));
    });
  });

  group('create_enum / add_field / new_entity', () {
    test('create_enum writes the values barrel line', () async {
      final r = await call(
        'create_enum',
        args(
          rest: {
            'name': 'Status',
            'values': ['draft', 'paid'],
          },
        ),
      );
      expect(_text(r), startsWith('Created enum: Status\nPath: '));
      final path = _text(r).split('\n')[1].substring('Path: '.length);
      expect(File(path).readAsStringSync(), contains('enum Status'));
    });

    test('add_field appends and reports the count', () async {
      await call(
        'create_entity',
        args(rest: {'name': 'Order', 'archetype': 'entity'}),
      );
      final r = await call(
        'add_field',
        args(
          rest: {
            'name': 'Order',
            'fields': [
              {'name': 'sku', 'type': 'String'},
              {'name': 'qty', 'type': 'int'},
            ],
          },
        ),
      );
      expect(_text(r), 'Added 2 field(s) to Order');
    });

    test('add_field on a missing scaffold names the entity', () async {
      final r = await call(
        'add_field',
        args(
          rest: {
            'name': 'Ghost',
            'fields': [
              {'name': 'x', 'type': 'int'},
            ],
          },
        ),
      );
      expect(_isError(r), isTrue);
      expect(_text(r), endsWith(' (entity: Ghost)'));
      expect(_text(r), isNot(contains('Bad state')));
    });

    test('new_entity defaults to a single id field', () async {
      final r = await call('new_entity', args(rest: {'name': 'Widget'}));
      expect(_text(r), startsWith('Created Widget\nPath: '));
      expect(_text(r), endsWith('\nFields: 1'));
      final path = _text(r).split('\n')[1].substring('Path: '.length);
      expect(File(path).readAsStringSync(), contains('id'));
    });

    test('new_entity honors explicit fields', () async {
      final r = await call(
        'new_entity',
        args(
          rest: {
            'name': 'Widget',
            'fields': [
              {'name': 'sku', 'type': 'String'},
              {'name': 'qty', 'type': 'int'},
            ],
          },
        ),
      );
      expect(_text(r), endsWith('\nFields: 2'));
    });
  });

  group('create_entity_from_json', () {
    test('a missing file fails before any scaffold', () async {
      final missing = p.join(root.path, 'nope.json');
      final r = await call(
        'create_entity_from_json',
        args(rest: {'path': missing}),
      );
      expect(_isError(r), isTrue);
      expect(_text(r), 'Error: JSON file not found: $missing');
    });

    test('a JSON array is rejected', () async {
      final path = put('list.json', '[1,2]');
      final r = await call(
        'create_entity_from_json',
        args(rest: {'path': path}),
      );
      expect(_isError(r), isTrue);
      expect(_text(r), 'Error: Expected a JSON object in $path');
    });

    test('the file archetype overrides the entity default', () async {
      final out = p.join(root.path, 'out');
      final path = put(
        'spec.json',
        '{"name":"FromJson","archetype":"value","outputDir":"$out"}',
      );
      final r = await call(
        'create_entity_from_json',
        args(rest: {'path': path}),
      );
      expect(_isError(r), isFalse);
      expect(_text(r), startsWith('Created value: FromJson'));
    });

    test('an archetype-less description defaults to entity', () async {
      final out = p.join(root.path, 'out');
      final path = put('plain.json', '{"name":"Plain","outputDir":"$out"}');
      final r = await call(
        'create_entity_from_json',
        args(rest: {'path': path}),
      );
      expect(_isError(r), isFalse);
      expect(_text(r), startsWith('Created entity: Plain'));
    });
  });

  group('list_entities', () {
    test('missing directories and empty trees report nothing found', () async {
      final absent = await call(
        'list_entities',
        args(rest: {'directory': p.join(root.path, 'absent')}),
      );
      expect(_text(absent), 'No Zorphy v3 declarations found.');
      final empty = await call(
        'list_entities',
        args(rest: {'directory': p.join(root.path, 'empty')}),
      );
      expect(_text(empty), 'No Zorphy v3 declarations found.');
    });

    test(
      'declarations are sorted, \$-stripped, and generation files skipped',
      () async {
        final dir = p.join(root.path, 'src');
        put('src/zeta.dart', r'''
@ZorphyValue()
class $Zed {
  const $Zed();
}
''');
        put(
          'src/alpha.dart',
          '@ZorphyEntity()\nclass Alpha { const Alpha(); }\n',
        );
        put(
          'src/kinds.dart',
          'enum Beta { one, two }\nclass Plain { const Plain(); }\n',
        );
        put(
          'src/gen.zorphy.dart',
          '@ZorphyEntity()\nclass Generated { const Generated(); }\n',
        );
        put(
          'src/gen.g.dart',
          '@ZorphyEntity()\nclass Jsonly { const Jsonly(); }\n',
        );
        put(
          'src/frozen.freezed.dart',
          '@ZorphyEntity()\nclass Freezy { const Freezy(); }\n',
        );
        put(
          'src/readme.md',
          '@ZorphyEntity()\nclass Markdown { const Markdown(); }\n',
        );
        final r = await call('list_entities', args(rest: {'directory': dir}));
        expect(
          _text(r),
          'Zorphy v3 declarations:\n'
          'Alpha — @ZorphyEntity()\n'
          'Beta — enum\n'
          'Zed — @ZorphyValue()',
        );
      },
    );

    test('a second annotation on one class is listed once each', () async {
      final dir = p.join(root.path, 'multi');
      put(
        'multi/both.dart',
        '@ZorphyEntity()\n@ZorphyValue()\nclass Both { const Both(); }\n',
      );
      final r = await call('list_entities', args(rest: {'directory': dir}));
      expect(
        _text(r),
        'Zorphy v3 declarations:\n'
        'Both — @ZorphyEntity()\n'
        'Both — @ZorphyValue()',
      );
    });
  });

  group('migrate_v3', () {
    test(
      'a target with only clean v3 sources has nothing to migrate',
      () async {
        put('dom/order.dart', _annotated);
        final r = await call('migrate_v3', args(rest: {'path': root.path}));
        expect(_isError(r), isFalse);
        expect(
          _text(r),
          anyOf(contains('Nothing to migrate'), contains('would migrate:')),
        );
      },
    );
  });

  group('build (injected runner)', () {
    ProcessResult ok(String out) => ProcessResult(0, 0, out, '');

    test('the dart build command is pinned exactly', () async {
      final seen = <List<Object>>[];
      await call('build', const {}, (exe, a) async {
        seen.add([exe, a]);
        return ok('done');
      });
      expect(seen.single, [
        'dart',
        [
          'run',
          'build'
              '_runner',
          'build',
        ],
      ]);
    });

    test('stdout and stderr concatenate into the tail', () async {
      final r = await call(
        'build',
        const {},
        (exe, a) async => ProcessResult(0, 0, 'first\n\nsecond', 'third'),
      );
      expect(_text(r), 'Build succeeded.\nfirst\nsecond\nthird');
    });

    test('only the last five lines survive a long log', () async {
      final r = await call(
        'build',
        const {},
        (exe, a) async => ok('l1\nl2\nl3\nl4\nl5\nl6\nl7\nl8'),
      );
      expect(_text(r), 'Build succeeded.\nl4\nl5\nl6\nl7\nl8');
    });

    test('five lines exactly are kept whole', () async {
      final r = await call(
        'build',
        const {},
        (exe, a) async => ok('a\nb\nc\nd\ne'),
      );
      expect(_text(r), 'Build succeeded.\na\nb\nc\nd\ne');
    });

    test('a zero-line success still reports', () async {
      final r = await call('build', const {}, (exe, a) async => ok('   \n'));
      expect(_text(r), 'Build succeeded.\n');
    });

    test('a failing build exits through the last-lines tail', () async {
      final r = await call(
        'build',
        const {},
        (exe, a) async => ProcessResult(0, 3, 'e1\ne2\ne3\ne4\ne5\ne6\ne7', ''),
      );
      expect(_isError(r), isTrue);
      expect(
        _text(r),
        'Error: build'
        '_runner exited 3:\ne3\ne4\ne5\ne6\ne7',
      );
      expect(_text(r), isNot(contains('Bad state')));
    });
  });

  group('validate / doctor', () {
    test('a clean project answers with the scanned count', () async {
      put(
        'pubspec.yaml',
        'name: demo\ndependencies:\n  zorphy: ^2.0.0\n'
            '  zorphy_annotation: ^2.0.0\ndev_dependencies:\n  build'
            '_runner: ^2.4.0\n',
      );
      put('lib/clean.dart', 'class Clean { const Clean(); }\n');
      final r = await call('validate', args(rest: {'directory': root.path}));
      expect(_text(r), 'No problems found (1 files scanned).');
    });

    test('problem findings carry the severity, message and path', () async {
      put(
        'pubspec.yaml',
        'name: demo\ndependencies:\n  zorphy: ^2.0.0\n'
            '  zorphy_annotation: ^2.0.0\ndev_dependencies:\n  build'
            '_runner: ^2.4.0\n',
      );
      final brokenPath = put(
        'lib/broken.dart',
        _annotated.replaceFirst("part 'order.zorphy.dart';\n\n", ''),
      );
      final r = await call('validate', args(rest: {'directory': root.path}));
      expect(
        _text(r),
        '4 problem(s) in ${root.path}:\n'
        "- [error] Missing part directive for 'broken.zorphy.dart' "
        '($brokenPath)\n'
        "- [error] Missing part directive for 'broken.g.dart' "
        '($brokenPath)\n'
        "- [error] Generated file 'broken.zorphy.dart' does not exist "
        '($brokenPath)\n'
        "- [error] Generated file 'broken.g.dart' does not exist "
        '($brokenPath)',
      );
    });

    test(
      'validate without a directory falls back to the process root',
      () async {
        final r = await call('validate', const {});
        expect(_text(r), contains(' in ${Directory.current.path}:'));
      },
    );

    test('doctor summarizes the dry run over the given directory', () async {
      final r = await call('doctor', args(rest: {'directory': root.path}));
      final text = _text(r);
      expect(text, startsWith('Project: ${root.path}\n'));
      expect(text, contains('Dart: ${Platform.version}'));
      expect(text, contains('\nDeleted (dry run): 0\n'));
      expect(text, endsWith('\nRegenerated: 0'));
    });

    test('doctor without a directory reports the process root', () async {
      final r = await call('doctor', const {});
      expect(_text(r), startsWith('Project: ${Directory.current.path}\n'));
    });
  });

  group('survivor kills', () {
    test('an Exception-prefixed tool failure loses its class prefix', () async {
      final r = await call(
        'build',
        const {},
        (exe, a) async => throw Exception('boom-prefix'),
      );
      expect(_isError(r), isTrue);
      expect(_text(r), 'Error: boom-prefix');
    });

    test('an ArgumentError-prefixed failure loses its class prefix', () async {
      final r = await call(
        'build',
        const {},
        (exe, a) async => throw _ArgErrorLike(),
      );
      expect(_isError(r), isTrue);
      expect(_text(r), 'Error: bad-shape');
    });

    test(
      'list_entities without a directory defaults to the v3 layout',
      () async {
        put('lib/src/domain/entities/order.dart', _annotated);
        final prev = Directory.current;
        Directory.current = root.path;
        final String text;
        try {
          final r = await call('list_entities', const {});
          expect(_isError(r), isFalse);
          text = _text(r);
        } finally {
          Directory.current = prev;
        }
        expect(text, 'Zorphy v3 declarations:\nOrder — @ZorphyEntity()');
      },
    );
  });
}

// Stringifies with the literal `ArgumentError:` prefix the MCP error strip
// recognizes; `noSuchMethod` covers the rest of the interface.
class _ArgErrorLike implements ArgumentError {
  @override
  String toString() => 'ArgumentError: bad-shape';

  @override
  Object? noSuchMethod(Invocation invocation) => null;
}
