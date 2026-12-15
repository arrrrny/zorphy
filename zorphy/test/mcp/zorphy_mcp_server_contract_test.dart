import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart';
import 'package:zorphy/src/version.dart';

import '../support/mcp_harness.dart';

/// The mutation-gate contract for `lib/src/mcp/zorphy_mcp_server.dart`.
///
/// The manifest rung that grades that file runs THIS suite (it is the cheapest
/// command that reaches every one of its mutants), so each behavior a mutant
/// can change is pinned here: the singleton identity, the whole stdio request
/// surface in ONE server process, `--version`, and a broken stdout. The
/// integration suite next to it (`zorphy_mcp_server_test.dart`) keeps the slow
/// end-to-end tool flows; duplicating them here would only make every mutant
/// pay for them again.
void main() {
  group('SharedResources', () {
    test('instance is one singleton', () async {
      final concurrent = await Future.wait([
        SharedResources.instance,
        SharedResources.instance,
        SharedResources.instance,
      ]);
      expect(identical(concurrent[0], concurrent[1]), isTrue);
      expect(identical(concurrent[1], concurrent[2]), isTrue);
      expect(identical(concurrent[0], await SharedResources.instance), isTrue);
    });
  });

  group('stdio contract', () {
    late Directory workdir;

    setUp(() async {
      workdir = await scratchProject(name: 'mcp_contract');
    });

    Future<Process> startServer() =>
        Process.start('dart', [
          '--packages=$zorphyRoot/.dart_tool/package_config.json',
          'run',
          '$zorphyRoot/bin/zorphy_mcp_server.dart',
        ], workingDirectory: workdir.path).then((process) {
          addTearDown(() async {
            process.kill();
            await process.exitCode;
          });
          return process;
        });

    test('--version prints the package version and exits', () async {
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
    }, timeout: const Timeout(Duration(minutes: 5)));

    test(
      'every request shape answers once, and a broken stdin shuts it down',
      () async {
        final process = await startServer();

        final (stderrText, stderrDone) = captureStderr(process);
        final lines = StreamIterator(
          process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );

        Future<Map<String, dynamic>> nextResponse() async {
          final moved = await lines.moveNext().timeout(
            const Duration(seconds: 90),
            onTimeout: () =>
                fail('the server wrote no response line for the last request'),
          );
          expect(moved, isTrue);
          return jsonDecode(lines.current) as Map<String, dynamic>;
        }

        Future<void> send(Object payload) async {
          process.stdin.writeln(
            payload is String ? payload : jsonEncode(payload),
          );
          await process.stdin.flush().timeout(const Duration(seconds: 30));
        }

        await send({'jsonrpc': '2.0', 'id': 1, 'method': 'initialize'});
        final initialize = await nextResponse();
        expect(initialize['id'], 1);
        final initialized = initialize['result'] as Map<String, dynamic>;
        expect(initialized['protocolVersion'], '2024-11-05');
        expect((initialized['serverInfo'] as Map)['name'], 'zorphy');
        expect((initialized['serverInfo'] as Map)['version'], packageVersion);
        expect((initialized['capabilities'] as Map)['tools'], isEmpty);

        // A notification carrying an id still answers, with an EMPTY payload:
        // the switch case must match it, not fall through to not-found, whose
        // error envelope would carry the id and the -32601 code.
        await send({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'notifications/initialized',
        });
        expect(await nextResponse(), isEmpty);

        await send({'jsonrpc': '2.0', 'id': 3, 'method': 'nope'});
        final unknownMethod = await nextResponse();
        expect((unknownMethod['error'] as Map)['code'], -32601);
        expect((unknownMethod['error'] as Map)['message'], contains('nope'));

        await send({'jsonrpc': '2.0', 'id': 4, 'method': 'tools/list'});
        final listed = await nextResponse();
        expect((listed['result'] as Map)['tools'] as List, isNotEmpty);

        await send({
          'jsonrpc': '2.0',
          'id': 5,
          'method': 'tools/call',
          'params': {'name': 'nope', 'arguments': <String, dynamic>{}},
        });
        final unknownTool = await nextResponse();
        final unknownToolResult = unknownTool['result'] as Map<String, dynamic>;
        expect(unknownToolResult['isError'], isTrue);
        expect(
          ((unknownToolResult['content'] as List).single as Map)['text'],
          'Error: Unknown tool: nope',
        );

        // Neither a blank line nor JSON that is not an object is a request:
        // both are skipped silently, so the NEXT response is still id 6.
        await send('   ');
        await send('[1, 2]');
        await send({'jsonrpc': '2.0', 'id': 6, 'method': 'tools/list'});
        expect((await nextResponse())['id'], 6);

        // A request whose params are not an object fails inside the
        // dispatcher, outside the tool try: the answer is sanitized.
        await send({
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'tools/call',
          'params': <dynamic>[],
        });
        final internalError = await nextResponse();
        expect((internalError['error'] as Map)['code'], -32603);
        expect((internalError['error'] as Map)['message'], 'Internal error');

        expect(stderrText.toString(), contains('starting...'));

        // An undecodable byte ends the stream: the handler reports it, the
        // queued work drains, and the exit is clean (0), never a crash.
        process.stdin.add([0xFF, 0xFE, 0x0A]);
        await process.stdin.flush().timeout(const Duration(seconds: 30));
        expect(await process.exitCode.timeout(const Duration(seconds: 60)), 0);
        // exitCode orders against termination, not against delivery of the
        // last stderr chunk to the listener above.
        await stderrDone.timeout(const Duration(seconds: 30));
        expect(stderrText.toString(), contains('stdin stream failed'));
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );

    test(
      'a broken stdout is reported by the queue error handler, not unhandled',
      () async {
        // The child's stdout is closed before the server starts, so its first
        // response write fails. The failure is handled when the queue link is
        // chained (and reported on stderr) instead of escaping as an unhandled
        // async error, and it ends the session by itself.
        final process = await Process.start('bash', [
          '-c',
          'exec dart --packages="\$1/.dart_tool/package_config.json" '
              'run "\$1/bin/zorphy_mcp_server.dart" 1>&-',
          '_',
          zorphyRoot,
        ], workingDirectory: workdir.path);
        addTearDown(() async {
          process.kill();
          await process.exitCode;
        });

        final (stderrText, stderrDone) = captureStderr(process);
        process.stdin.writeln('{"jsonrpc":"2.0","id":1,"method":"tools/list"}');
        await process.stdin.flush().timeout(const Duration(seconds: 30));
        // stdin is deliberately left open: the output failure alone must end
        // the session, not a client-side EOF.
        expect(
          await process.exitCode.timeout(const Duration(seconds: 60)),
          0,
          reason: 'a broken stdout ends the session cleanly',
        );
        await stderrDone.timeout(const Duration(seconds: 30));
        expect(
          stderrText.toString(),
          contains('queued request failed'),
          reason: 'the queue error is reported, never swallowed',
        );
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );
  });
}

/// Captures [process]'s stderr and completes when the stream is done, so a
/// diagnostic assertion never races process exit.
(StringBuffer, Future<void>) captureStderr(Process process) {
  final text = StringBuffer();
  final done = Completer<void>();
  void complete() {
    if (!done.isCompleted) done.complete();
  }

  process.stderr
      .transform(utf8.decoder)
      .listen(
        text.write,
        onDone: complete,
        onError: (Object _, StackTrace __) => complete(),
      );
  return (text, done.future);
}
