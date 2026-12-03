import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart';

/// Row 72 (specs/440): pin the MCP server's JSON-RPC contract in-process.
///
/// Every path is driven through the exported seams (`handleMcpRequest`,
/// `processLine`, `serveMcp`) with temp project dirs — the `build` tool's
/// spawn goes through the injected [McpProcessRunner], never a real process.
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mcp72');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  Map<String, dynamic> resultOf(Map<String, dynamic> r) =>
      (r['result'] as Map).cast<String, dynamic>();

  String textOf(Map<String, dynamic> r) =>
      ((resultOf(r)['content'] as List).first as Map)['text'] as String;

  bool isErrorOf(Map<String, dynamic> r) => resultOf(r)['isError'] == true;

  Map<String, dynamic> call(
    String method, {
    Map<String, dynamic>? params,
    Object? id,
  }) => {
    'jsonrpc': '2.0',
    'method': method,
    if (params != null) 'params': params,
    if (id != null) 'id': id,
  };

  group('serveMcp', () {
    test('--version prints the version and nothing else', () {
      final out = StringBuffer();
      final err = StringBuffer();
      serveMcp(
        ['--version'],
        input: const Stream.empty(),
        out: out,
        errOut: err,
      );

      expect(out.toString().trim(), 'Zorphy MCP Server v3.0.0');
      expect(err.toString(), '');
    });

    test('blank lines are skipped', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      final input = Stream<List<int>>.value(
        utf8.encode('   \n\n{"id":9,"method":"ping"}\n'),
      );
      serveMcp([], input: input, out: out, errOut: err);

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(out.toString(), contains('"id":9'));
      expect(out.toString().split('\n').where((l) => l.isNotEmpty).length, 1);
    });

    test('a second request is queued behind the first', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      final input = Stream<List<int>>.fromIterable([
        utf8.encode('{"id":1,"method":"tools/list"}\n'),
        utf8.encode('{"id":2,"method":"tools/list"}\n'),
      ]);
      serveMcp([], input: input, out: out, errOut: err);

      await Future<void>.delayed(const Duration(milliseconds: 400));
      final ids = out
          .toString()
          .split('\n')
          .where((l) => l.isNotEmpty)
          .map((l) => (jsonDecode(l) as Map<String, dynamic>)['id'])
          .toList();
      expect(ids, [1, 2]);
    });
  });

  group('processLine', () {
    test('writes an encoded response for a request with an id', () async {
      final out = StringBuffer();
      await processLine('{"id":7,"method":"initialize"}', out: out);

      final decoded = (jsonDecode(out.toString().trim()) as Map)
          .cast<String, dynamic>();
      expect(decoded['id'], 7);
      final result = (decoded['result'] as Map).cast<String, dynamic>();
      expect(result['protocolVersion'], '2024-11-05');
      expect((result['serverInfo'] as Map)['name'], 'zorphy');
    });

    test('a notification (no id) writes nothing', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      await processLine(
        '{"method":"notifications/initialized"}',
        out: out,
        errOut: err,
      );

      expect(out.toString(), '');
      expect(err.toString(), '');
    });

    test('a non-object JSON payload is dropped silently', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      await processLine('[1,2,3]', out: out, errOut: err);

      expect(out.toString(), '');
      expect(err.toString(), '');
    });

    test(
      'unparseable JSON is reported on stderr and writes no response',
      () async {
        final out = StringBuffer();
        final err = StringBuffer();
        await processLine('}{ not json', out: out, errOut: err);

        expect(out.toString(), '');
        expect(err.toString(), contains('Error:'));
      },
    );

    test('a JSON scalar is dropped without an error', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      await processLine('"just text"', out: out, errOut: err);

      expect(out.toString(), '');
      expect(err.toString(), '');
    });
  });

  group('handleMcpRequest', () {
    test('initialize advertises the protocol and capabilities', () async {
      final r = await handleMcpRequest(call('initialize', id: 1));

      expect(r['jsonrpc'], '2.0');
      expect(resultOf(r)['protocolVersion'], '2024-11-05');
      expect(
        (resultOf(r)['capabilities'] as Map<String, dynamic>)['tools'],
        isA<Map<String, dynamic>>(),
      );
    });

    test('notifications/initialized returns an empty object', () async {
      expect(
        await handleMcpRequest(call('notifications/initialized')),
        isEmpty,
      );
    });

    test('an unknown method is a -32601 error', () async {
      final r = await handleMcpRequest(call('nope/nope', id: 3));

      expect((r['error'] as Map)['code'], -32601);
      expect((r['error'] as Map)['message'], contains('nope/nope'));
    });

    test('tools/list advertises every tool', () async {
      final r = await handleMcpRequest(call('tools/list', id: 2));
      final names = (resultOf(r)['tools'] as List)
          .map((t) => (t as Map)['name'])
          .toList();

      expect(
        names,
        containsAll([
          'create_entity',
          'create_enum',
          'add_field',
          'list_entities',
          'migrate_v3',
          'new_entity',
          'create_entity_from_json',
          'build',
          'validate',
          'doctor',
        ]),
      );
    });

    test(
      'tools/call with no arguments still dispatches list_entities',
      () async {
        final r = await handleMcpRequest(
          call('tools/call', params: {'name': 'list_entities'}, id: 4),
        );

        expect(isErrorOf(r), isFalse);
        expect(textOf(r), contains('Zorphy'));
      },
    );
  });

  group('tool dispatch', () {
    test(
      'an unknown tool is an error result, not a thrown exception',
      () async {
        final r = await handleMcpRequest(
          call('tools/call', params: {'name': 'does_not_exist'}, id: 5),
        );

        expect(isErrorOf(r), isTrue);
        expect(textOf(r), contains('Unknown tool'));
      },
    );

    test('a failing tool strips the runtime prefix from its message', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {'name': 'X'},
          },
          id: 6,
        ),
      );

      final text = textOf(r);
      expect(isErrorOf(r), isTrue);
      expect(text.startsWith('Error: '), isTrue);
      expect(text, isNot(contains('StateError: ')));
    });

    test('create_entity dry run previews without writing', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {
              'name': 'Widget',
              'archetype': 'entity',
              'outputDir': root.path,
              'dryRun': true,
            },
          },
          id: 8,
        ),
      );

      final text = textOf(r);
      expect(text, startsWith('Would create entity:'));
      expect(Directory(root.path).listSync(), isEmpty);
    });

    test('create_entity writes the scaffold when not a dry run', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {
              'name': 'Gadget',
              'archetype': 'value',
              'outputDir': root.path,
            },
          },
          id: 9,
        ),
      );

      final text = textOf(r);
      expect(text, startsWith('Created value:'));
      expect(Directory(root.path).listSync(), isNotEmpty);
    });

    test('create_enum reports the enum name and path', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_enum',
            'arguments': {
              'name': 'Colour',
              'values': ['red', 'green'],
              'outputDir': root.path,
            },
          },
          id: 10,
        ),
      );

      final text = textOf(r);
      expect(text, startsWith('Created enum: Colour'));
      expect(text, contains('Path: '));
    });

    test('add_field appends fields to an existing scaffold', () async {
      await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {
              'name': 'Person',
              'archetype': 'entity',
              'outputDir': root.path,
            },
          },
          id: 11,
        ),
      );

      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'add_field',
            'arguments': {
              'name': 'Person',
              'outputDir': root.path,
              'fields': [
                {'name': 'age', 'type': 'int'},
              ],
            },
          },
          id: 12,
        ),
      );

      expect(textOf(r), 'Added 1 field(s) to Person');
    });

    test('add_field on a missing entity surfaces the reason', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'add_field',
            'arguments': {
              'name': 'Ghost',
              'outputDir': root.path,
              'fields': [
                {'name': 'a', 'type': 'int'},
              ],
            },
          },
          id: 13,
        ),
      );

      expect(isErrorOf(r), isTrue);
      expect(textOf(r), contains('(entity: Ghost)'));
    });

    test('new_entity defaults to a single id field', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'new_entity',
            'arguments': {'name': 'Widget2', 'outputDir': root.path},
          },
          id: 14,
        ),
      );

      final text = textOf(r);
      expect(text, startsWith('Created Widget2'));
      expect(text, endsWith('Fields: 1'));
    });

    test('list_entities reports the archetype annotations it finds', () async {
      await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {
              'name': 'Listed',
              'archetype': 'entity',
              'outputDir': root.path,
            },
          },
          id: 15,
        ),
      );

      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'list_entities',
            'arguments': {'directory': root.path},
          },
          id: 16,
        ),
      );

      expect(textOf(r), contains('Zorphy v3 declarations'));
      expect(textOf(r), contains('Listed — @ZorphyEntity('));
    });

    test('list_entities on a missing directory reports none found', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'list_entities',
            'arguments': {'directory': '${root.path}/absent'},
          },
          id: 17,
        ),
      );

      expect(textOf(r), 'No Zorphy v3 declarations found.');
    });

    test(
      'create_entity_from_json defaults a missing archetype to entity',
      () async {
        final json = File('${root.path}/desc.json')
          ..writeAsStringSync(jsonEncode({'name': 'FromJson'}));
        final saved = Directory.current;
        try {
          Directory.current = root.path;
          final r = await handleMcpRequest(
            call(
              'tools/call',
              params: {
                'name': 'create_entity_from_json',
                'arguments': {'path': json.path},
              },
              id: 18,
            ),
          );

          expect(textOf(r), startsWith('Created entity:'));
        } finally {
          Directory.current = saved;
        }
      },
    );

    test('create_entity_from_json rejects a missing file', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity_from_json',
            'arguments': {'path': '${root.path}/nope.json'},
          },
          id: 19,
        ),
      );

      expect(isErrorOf(r), isTrue);
      expect(textOf(r), contains('JSON file not found'));
    });

    test('create_entity_from_json rejects a non-object document', () async {
      final json = File('${root.path}/arr.json')
        ..writeAsStringSync(jsonEncode([1, 2]));
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity_from_json',
            'arguments': {'path': json.path},
          },
          id: 20,
        ),
      );

      expect(textOf(r), contains('Expected a JSON object'));
    });

    test('validate formats findings with and without a file path', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'validate',
            'arguments': {'directory': root.path},
          },
          id: 49,
        ),
      );

      final text = textOf(r);
      expect(text, contains('problem(s) in'));
      for (final line in text.split('\n')) {
        if (line.contains('[')) {
          expect(line.startsWith('- ['), isTrue, reason: line);
        }
      }
      expect(text, isNot(contains('()')));
      expect(text, contains(' ('));
    });

    test('validate reports a clean project', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'validate',
            'arguments': {'directory': root.path},
          },
          id: 21,
        ),
      );

      expect(textOf(r), contains('problem(s) in'));
    });

    test('doctor reports project health', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'doctor',
            'arguments': {'directory': root.path},
          },
          id: 22,
        ),
      );

      final text = textOf(r);
      expect(text, contains('Project: '));
      expect(text, contains('Health: '));
      expect(text, contains('Deleted (dry run): 0'));
    });

    test('build uses the injected runner and reports its tail', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {'name': 'build', 'arguments': const <String, dynamic>{}},
          id: 23,
        ),
        processRunner: (_, __) async => _FakeProcess(0, 'line1\nline2'),
      );

      expect(textOf(r), startsWith('Build succeeded.'));
      expect(textOf(r), contains('line2'));
    });

    test('a failed build keeps only the last five lines', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {'name': 'build', 'arguments': const <String, dynamic>{}},
          id: 24,
        ),
        processRunner: (_, __) async => _FakeProcess(2, 'a\nb\nc\nd\ne\nf\ng'),
      );

      final text = textOf(r);
      expect(isErrorOf(r), isTrue);
      expect(text, contains('build_runner exited 2'));
      expect(text, contains('c\nd\ne\nf\ng'));
      expect(text, isNot(contains('\na\n')));
    });

    test('migrate_v3 surfaces a non-zero exit', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'migrate_v3',
            'arguments': {'path': '${root.path}/absent'},
          },
          id: 25,
        ),
      );

      expect(isErrorOf(r), isTrue);
      expect(textOf(r), contains('migrate_v3 exited'));
    });
  });

  group('argument decoding', () {
    test('a nullable object-form field keeps its trailing ?', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {
              'name': 'Nullable1',
              'archetype': 'value',
              'outputDir': root.path,
              'fields': [
                {'name': 'note', 'type': 'String?'},
              ],
            },
          },
          id: 26,
        ),
      );

      expect(isErrorOf(r), isNot(true));
    });

    test('a union variant in object form is accepted', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {
              'name': 'Shape',
              'archetype': 'union',
              'outputDir': root.path,
              'variants': [
                {'name': 'Circle'},
              ],
            },
          },
          id: 27,
        ),
      );

      expect(isErrorOf(r), isNot(true));
    });

    test(
      'a malformed string variant is rejected with the expected shape',
      () async {
        final r = await handleMcpRequest(
          call(
            'tools/call',
            params: {
              'name': 'create_entity',
              'arguments': {
                'name': 'BadShape',
                'archetype': 'union',
                'outputDir': root.path,
                'variants': ['NoColonHere'],
              },
            },
            id: 28,
          ),
        );

        expect(isErrorOf(r), isTrue);
        expect(textOf(r), contains('Invalid variant'));
      },
    );

    test(
      'a string variant with a field list splits on depth-0 commas',
      () async {
        final r = await handleMcpRequest(
          call(
            'tools/call',
            params: {
              'name': 'create_entity',
              'arguments': {
                'name': 'Pair',
                'archetype': 'union',
                'outputDir': root.path,
                'variants': ['Left:a:String,b:Map<String, int>'],
              },
            },
            id: 29,
          ),
        );

        expect(isErrorOf(r), isFalse);
        expect(textOf(r), startsWith('Created union:'));
      },
    );

    test('an empty field list in a variant yields no fields', () async {
      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'create_entity',
            'arguments': {
              'name': 'Empty',
              'archetype': 'union',
              'outputDir': root.path,
              'variants': ['Nothing:'],
            },
          },
          id: 30,
        ),
      );

      expect(isErrorOf(r), isFalse);
      expect(textOf(r), startsWith('Created union:'));
    });
  });
  // --- Supplement: exact schema + remaining branches (row 72) ---

  const fieldSchema = {
    'type': 'object',
    'properties': {
      'name': {'type': 'string'},
      'type': {'type': 'string'},
    },
    'required': ['name', 'type'],
  };
  const fieldsSchema = {'type': 'array', 'items': fieldSchema};

  test(
    'tools/list pins every description, enum, default and required list',
    () async {
      final r = await handleMcpRequest(call('tools/list', id: 40));

      expect(
        jsonEncode(resultOf(r)['tools']),
        jsonEncode(<Map<String, dynamic>>[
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
                'fields': fieldsSchema,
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
            'description':
                'Quick-create a minimal v3 entity (CLI: zorphy new).',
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
            'description':
                'Run build_runner over the project (CLI: zorphy build).',
            'inputSchema': {
              'type': 'object',
              'properties': <String, dynamic>{},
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
              },
            },
          },
          {
            'name': 'doctor',
            'description':
                'Diagnose stale generated files (CLI: zorphy doctor).',
            'inputSchema': {
              'type': 'object',
              'properties': {
                'directory': {'type': 'string', 'default': '.'},
              },
            },
          },
        ]),
      );
    },
  );

  test('the startup banner goes to stderr, not stdout', () async {
    final out = StringBuffer();
    final err = StringBuffer();
    serveMcp([], input: const Stream.empty(), out: out, errOut: err);

    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(out.toString(), '');
    expect(err.toString(), contains('Zorphy MCP Server v3.0.0 starting...'));
  });

  test(
    'a request whose method is not a string yields an internal error',
    () async {
      final out = StringBuffer();
      final err = StringBuffer();
      await processLine('{"id":5,"method":123}', out: out, errOut: err);

      final decoded = (jsonDecode(out.toString().trim()) as Map)
          .cast<String, dynamic>();
      expect(decoded['id'], 5);
      expect((decoded['error'] as Map)['code'], -32603);
      expect((decoded['error'] as Map)['message'], contains('Internal error'));
      expect(err.toString(), contains('Error:'));
    },
  );

  test('the default entities directory is the documented path', () {
    expect(defaultEntitiesDirectory, 'lib/src/domain/entities');
  });

  test('the error prefix pattern names every runtime prefix', () {
    expect(
      errorPrefixPattern,
      r'^(Bad state|Exception|StateError|ArgumentError|Invalid argument\(s\)): ',
    );
  });

  test('a tool error message never keeps a runtime prefix', () async {
    final r = await handleMcpRequest(
      call(
        'tools/call',
        params: {
          'name': 'migrate_v3',
          'arguments': {'path': '/absent'},
        },
        id: 41,
      ),
    );
    final text = textOf(r);

    expect(text.startsWith('Error: '), isTrue);
    for (final p in const [
      'Bad state: ',
      'Exception: ',
      'StateError: ',
      'ArgumentError: ',
      'Invalid argument(s): ',
    ]) {
      expect(text, isNot(contains(p)), reason: p);
    }
  });

  test('list_entities defaults to lib/src/domain/entities', () async {
    final dir = Directory('${root.path}/lib/src/domain/entities')
      ..createSync(recursive: true);
    File(
      '${dir.path}/d.dart',
    ).writeAsStringSync('@ZorphyValue()\nabstract class D { const D(); }\n');

    final saved = Directory.current;
    try {
      Directory.current = root.path;
      final r = await handleMcpRequest(
        call('tools/call', params: {'name': 'list_entities'}, id: 42),
      );
      expect(textOf(r), contains('Zorphy v3 declarations'));
    } finally {
      Directory.current = saved;
    }
  });

  test(
    'list_entities skips generated, non-dart and non-file entries',
    () async {
      final dir = Directory('${root.path}/scan')..createSync(recursive: true);
      Directory('${dir.path}/folder.dart').createSync();
      File(
        '${dir.path}/a.g.dart',
      ).writeAsStringSync('@ZorphyValue()\nabstract class A { const A(); }\n');
      File(
        '${dir.path}/b.zorphy.dart',
      ).writeAsStringSync('@ZorphyValue()\nabstract class B { const B(); }\n');
      File(
        '${dir.path}/c.freezed.dart',
      ).writeAsStringSync('@ZorphyValue()\nabstract class C { const C(); }\n');
      File('${dir.path}/notes.txt').writeAsStringSync(
        '@ZorphyValue()\nabstract class Notes { const Notes(); }\n',
      );
      File('${dir.path}/keep.dart').writeAsStringSync(
        '@ZorphyEntity()\nabstract class Keep { const Keep(); }\n',
      );
      File('${dir.path}/other.dart').writeAsStringSync(
        '@ZorphyValue()\nabstract class Other { const Other(); }\n',
      );
      File('${dir.path}/plain.dart').writeAsStringSync('class Plain {}');

      final r = await handleMcpRequest(
        call(
          'tools/call',
          params: {
            'name': 'list_entities',
            'arguments': {'directory': dir.path},
          },
          id: 43,
        ),
      );

      final text = textOf(r);
      expect(text, contains('Keep — @ZorphyEntity()'));
      expect(text, contains('Other — @ZorphyValue()'));
      expect(text, isNot(contains('Plain')));
      expect(text, isNot(contains('A —')));
      expect(text, isNot(contains('B —')));
      expect(text, isNot(contains('C —')));
      expect(text, isNot(contains('Notes')));
    },
  );

  test('list_entities labels an enum declaration', () async {
    final dir = Directory('${root.path}/enums')..createSync(recursive: true);
    File('${dir.path}/e.dart').writeAsStringSync(
      '@ZorphyValue()\nabstract class V { const V(); }\nenum E { a, b }\n',
    );

    final r = await handleMcpRequest(
      call(
        'tools/call',
        params: {
          'name': 'list_entities',
          'arguments': {'directory': dir.path},
        },
        id: 44,
      ),
    );

    expect(textOf(r), contains('E — enum'));
    expect(textOf(r), contains('V — @ZorphyValue()'));
  });

  test(r'list_entities strips $ from a declaration name', () async {
    final dir = Directory('${root.path}/dollars')..createSync(recursive: true);
    File('${dir.path}/m.dart').writeAsStringSync(
      '@ZorphyValue()\nabstract class \$Money { const \$Money(); }\n',
    );

    final r = await handleMcpRequest(
      call(
        'tools/call',
        params: {
          'name': 'list_entities',
          'arguments': {'directory': dir.path},
        },
        id: 45,
      ),
    );

    final text = textOf(r);
    expect(text, contains('Money — @ZorphyValue()'));
    expect(text, isNot(contains(r'$Money —')));
  });

  test('a variant with a leading colon is rejected', () async {
    final r = await handleMcpRequest(
      call(
        'tools/call',
        params: {
          'name': 'create_entity',
          'arguments': {
            'name': 'LeadingColon',
            'archetype': 'union',
            'outputDir': root.path,
            'variants': [':a:String'],
          },
        },
        id: 46,
      ),
    );

    expect(isErrorOf(r), isTrue);
    expect(textOf(r), contains('Invalid variant'));
  });

  test('a short build output keeps every line', () async {
    final r = await handleMcpRequest(
      call(
        'tools/call',
        params: {'name': 'build', 'arguments': const <String, dynamic>{}},
        id: 47,
      ),
      processRunner: (_, __) async => _FakeProcess(0, 'only-line'),
    );

    expect(textOf(r), 'Build succeeded.\nonly-line');
  });

  test('an empty build output still succeeds', () async {
    final r = await handleMcpRequest(
      call(
        'tools/call',
        params: {'name': 'build', 'arguments': const <String, dynamic>{}},
        id: 48,
      ),
      processRunner: (_, __) async => _FakeProcess(0, '\n\n'),
    );

    expect(textOf(r), startsWith('Build succeeded.'));
    expect(isErrorOf(r), isFalse);
  });
}

/// Fake [Process] for the injected build runner.
class _FakeProcess implements Process {
  _FakeProcess(this._exitCode, String output)
    : _output = Stream<List<int>>.value(utf8.encode(output));

  final int _exitCode;
  final Stream<List<int>> _output;

  @override
  Future<int> get exitCode => Future<int>.value(_exitCode);

  @override
  Stream<List<int>> get stdout => _output;

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  int get pid => 4242;

  @override
  IOSink get stdin => throw UnsupportedError('not needed');

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;
}
