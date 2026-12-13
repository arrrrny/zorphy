import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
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
}
