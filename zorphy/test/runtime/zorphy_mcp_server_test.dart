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
        final r = await handleMcpRequest(
          call(
            'tools/call',
            params: {
              'name': 'create_entity_from_json',
              'arguments': {'path': json.path, 'outputDir': root.path},
            },
            id: 18,
          ),
        );

        expect(textOf(r), startsWith('Created entity:'));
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
