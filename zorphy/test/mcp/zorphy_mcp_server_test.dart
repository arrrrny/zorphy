import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart';
import 'package:zorphy/src/version.dart';

import '../support/mcp_harness.dart';

/// Each test spawns the real server, and a JIT compile of the analyzer-heavy
/// entrypoint does not fit the 30 s default under host load.
void slowTest(String description, Future<void> Function() body) =>
    test(description, body, timeout: const Timeout(Duration(minutes: 3)));

/// The paired suite for `lib/src/mcp/zorphy_mcp_server.dart` (AGENTS.md rule 9):
/// it drives the real server over stdio and pins the JSON-RPC envelope, the
/// error contract (a tool failure is a text result, never a dropped
/// connection) and the argument-optional tools.
void main() {
  group('zorphy MCP server', () {
    late Directory workdir;

    setUp(() async {
      workdir = await scratchProject(name: 'mcp_probe');
    });

    slowTest('--version prints the package version and exits', () async {
      final result = await Process.run('dart', [
        '--packages=$zorphyRoot/.dart_tool/package_config.json',
        'run',
        '$zorphyRoot/bin/zorphy_mcp_server.dart',
        '--version',
      ], workingDirectory: workdir.path);
      expect(result.exitCode, 0);
      expect(
        (result.stdout as String).trim(),
        'Zorphy MCP Server v$packageVersion',
      );
    });

    slowTest(
      'initialize advertises the protocol and server identity',
      () async {
        final response = await request(workdir, {
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'initialize',
        });
        expect(response['jsonrpc'], '2.0');
        expect(response['id'], 7);
        final result = response['result'] as Map<String, dynamic>;
        expect(result['protocolVersion'], '2024-11-05');
        expect((result['serverInfo'] as Map)['name'], 'zorphy');
        expect((result['capabilities'] as Map)['tools'], isEmpty);
      },
    );

    slowTest(
      'tools/list advertises unique, well-formed tool entries',
      () async {
        final response = await request(workdir, {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/list',
        });
        final tools = ((response['result'] as Map)['tools'] as List)
            .cast<Map<String, dynamic>>();
        expect(tools, isNotEmpty);
        final names = [for (final tool in tools) tool['name'] as String];
        expect(names.toSet(), hasLength(names.length));
        for (final tool in tools) {
          expect(tool['description'], isA<String>());
          expect(tool['inputSchema'], isA<Map<String, dynamic>>());
        }
      },
    );

    slowTest('an unknown method answers JSON-RPC method-not-found', () async {
      final response = await request(workdir, {
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'nope',
      });
      final error = response['error'] as Map<String, dynamic>;
      expect(error['code'], -32601);
      expect(error['message'], contains('nope'));
    });

    slowTest('an unknown tool is a text error result, not a drop', () async {
      final response = await request(workdir, {
        'jsonrpc': '2.0',
        'id': 4,
        'method': 'tools/call',
        'params': {'name': 'nope', 'arguments': <String, dynamic>{}},
      });
      final result = response['result'] as Map<String, dynamic>;
      expect(result['isError'], isTrue);
      expect(
        ((result['content'] as List).single as Map)['text'],
        'Error: Unknown tool: nope',
      );
    });

    slowTest('a tool call with null arguments reports an error text', () async {
      final response = await request(workdir, {
        'jsonrpc': '2.0',
        'id': 5,
        'method': 'tools/call',
        'params': {'name': 'create_entity'},
      });
      final result = response['result'] as Map<String, dynamic>;
      expect(result['isError'], isTrue);
      expect(
        ((result['content'] as List).single as Map)['text'],
        startsWith('Error:'),
      );
    });

    slowTest('list_entities is callable without arguments', () async {
      final response = await request(workdir, {
        'jsonrpc': '2.0',
        'id': 6,
        'method': 'tools/call',
        'params': {'name': 'list_entities'},
      });
      final result = response['result'] as Map<String, dynamic>;
      expect(result['isError'], isNot(true));
    });

    slowTest('a notification without an id writes no response', () async {
      final process = await Process.start('dart', [
        '--packages=$zorphyRoot/.dart_tool/package_config.json',
        'run',
        '$zorphyRoot/bin/zorphy_mcp_server.dart',
      ], workingDirectory: workdir.path);
      process.stdin.writeln(
        '{"jsonrpc":"2.0","method":"notifications/initialized"}',
      );
      await process.stdin.flush();
      // The server must stay up and answer the NEXT request normally: a
      // notification is not an error and must not close the loop.
      process.stdin.writeln('{"jsonrpc":"2.0","id":9,"method":"tools/list"}');
      await process.stdin.flush();
      final line = await process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 120));
      expect(line, contains('"id":9'));
      process.kill();
      await process.exitCode;
    });
  });

  group('field and variant decoding', () {
    test('splits on depth-0 commas only', () {
      expect(
        splitFieldList('a:String,b:Map<String, int>,c:List<Map<String, int>>'),
        <String>['a:String', 'b:Map<String, int>', 'c:List<Map<String, int>>'],
      );
      expect(splitFieldList(' , a:String , '), <String>['a:String']);
      expect(splitFieldList(''), isEmpty);
      expect(splitFieldList('only:String'), <String>['only:String']);
    });

    test('decodes object-form fields and strips a nullable marker', () {
      final nullable = decodeField({'name': 'note', 'type': 'String?'});
      expect(nullable.name, 'note');
      expect(nullable.type, 'String');
      expect(nullable.nullable, isTrue);

      final plain = decodeField({'name': 'count', 'type': 'int'});
      expect(plain.name, 'count');
      expect(plain.type, 'int');
      expect(plain.nullable, isFalse);
    });

    test('a null field list is empty, a list is decoded in order', () {
      expect(fieldDefinitions(null), isEmpty);
      final fields = fieldDefinitions(<Map<String, dynamic>>[
        {'name': 'a', 'type': 'String'},
        {'name': 'b', 'type': 'int'},
      ]);
      expect(fields.map((field) => field.name), <String>['a', 'b']);
      expect(fields.map((field) => field.type), <String>['String', 'int']);
    });

    test('variant strings parse the name and the field list', () {
      final variants = variantDefinitions(<String>[
        'Circle:radius:double,center:Point',
      ]);
      expect(variants.single.name, 'Circle');
      expect(variants.single.fields.map((field) => field.name), <String>[
        'radius',
        'center',
      ]);

      final bare = variantDefinitions(<String>['Empty:']);
      expect(bare.single.name, 'Empty');
      expect(bare.single.fields, isEmpty);
    });

    test('a variant string without a name separator is rejected', () {
      expect(() => variantDefinitions(<String>[':x']), throwsArgumentError);
      expect(
        () => variantDefinitions(<String>['noColon']),
        throwsArgumentError,
      );
    });

    test('variant objects decode their fields', () {
      final variants = variantDefinitions(<Map<String, dynamic>>[
        {
          'name': 'Square',
          'fields': <Map<String, dynamic>>[
            {'name': 'side', 'type': 'double'},
          ],
        },
      ]);
      expect(variants.single.name, 'Square');
      expect(variants.single.fields.single.name, 'side');
      expect(variants.single.fields.single.type, 'double');
    });

    test('the tool catalog lists each tool once', () {
      final tools = getTools();
      final names = <String>[for (final tool in tools) tool['name'] as String];
      expect(names.toSet(), hasLength(names.length));
      expect(
        names,
        containsAll(<String>[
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
      for (final tool in tools) {
        expect(tool['description'], isA<String>());
        expect(tool['inputSchema'], isA<Map<String, dynamic>>());
      }
    });
  });
}
