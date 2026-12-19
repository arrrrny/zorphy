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

        // A notification carrying an id still answers, with a JSON-RPC
        // response envelope: the switch case must match it, not fall through
        // to not-found, and an id-bearing request is never answered with a
        // bare `{}` (no jsonrpc/id members).
        await send({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'notifications/initialized',
        });
        final initializedResponse = await nextResponse();
        expect(initializedResponse['jsonrpc'], '2.0');
        expect(initializedResponse['id'], 2);
        expect(initializedResponse['result'], isEmpty);

        // An id of a type JSON-RPC forbids (boolean) is an invalid request,
        // answered with a null id because the request's cannot be echoed.
        await send({'jsonrpc': '2.0', 'id': true, 'method': 'tools/list'});
        final badId = await nextResponse();
        expect(badId['id'], isNull);
        expect((badId['error'] as Map)['code'], -32600);

        // An explicit null id is a request, not a notification: it answers.
        await send({'jsonrpc': '2.0', 'id': null, 'method': 'tools/list'});
        final nullId = await nextResponse();
        expect(nullId.containsKey('id'), isTrue);
        expect(nullId['id'], isNull);
        expect(nullId['result'], isNotNull);

        // A scalar params member is invalid for EVERY method, not only
        // tools/call.
        await send({
          'jsonrpc': '2.0',
          'id': 20,
          'method': 'tools/list',
          'params': 7,
        });
        final scalarParams = await nextResponse();
        expect(scalarParams['id'], 20);
        expect((scalarParams['error'] as Map)['code'], -32602);

        // An explicit null params member is PRESENT and not structured, so it
        // is invalid exactly like a scalar. An omitted member stays valid,
        // and a notification with null params stays silent.
        await send({
          'jsonrpc': '2.0',
          'id': 21,
          'method': 'tools/list',
          'params': null,
        });
        final nullParams = await nextResponse();
        expect(nullParams['id'], 21);
        expect((nullParams['error'] as Map)['code'], -32602);

        await send({
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
          'params': null,
        });
        await send({'jsonrpc': '2.0', 'id': 22, 'method': 'tools/list'});
        final afterNullNotification = await nextResponse();
        expect(afterNullNotification['id'], 22);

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

        // A blank line is skipped silently; a batch array is an invalid
        // request answered with -32600 (null id), then id 6 answers.
        await send('   ');
        await send('[1, 2]');
        final batch = await nextResponse();
        expect(batch['id'], isNull);
        expect((batch['error'] as Map)['code'], -32600);
        await send({'jsonrpc': '2.0', 'id': 6, 'method': 'tools/list'});
        expect((await nextResponse())['id'], 6);

        // A request whose params are not an object is invalid params.
        await send({
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'tools/call',
          'params': <dynamic>[],
        });
        final invalidParams = await nextResponse();
        expect((invalidParams['error'] as Map)['code'], -32602);

        expect(stderrText.toString(), contains('starting...'));

        // Invalid UTF-8 bytes no longer end the stream: they are replaced,
        // answered with -32700, and the loop keeps serving.
        process.stdin.add([0xFF, 0xFE, 0x0A]);
        await process.stdin.flush().timeout(const Duration(seconds: 30));
        final utf8Error = await nextResponse();
        expect(utf8Error['id'], isNull);
        expect((utf8Error['error'] as Map)['code'], -32700);
        await send({'jsonrpc': '2.0', 'id': 8, 'method': 'tools/list'});
        expect((await nextResponse())['id'], 8);

        // EOF still shuts the server down cleanly.
        await process.stdin.close();
        expect(await process.exitCode.timeout(const Duration(seconds: 60)), 0);
        // exitCode orders against termination, not against delivery of the
        // last stderr chunk to the listener above.
        await stderrDone.timeout(const Duration(seconds: 30));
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
          isNot(0),
          reason: 'a broken stdout is a failure, not a clean shutdown',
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
  group('JSON-RPC 2.0 conformance', () {
    late Directory workdir;

    setUp(() async {
      workdir = await scratchProject(name: 'mcp_conformance');
    });

    test(
      'invalid payloads answer the protocol errors, notifications stay silent',
      () async {
        final session = await McpSession.start(workdir);
        addTearDown(() async {
          await session.kill();
        });

        // Malformed JSON: -32700 with a null id (the id is unknowable).
        await session.sendRaw('{"jsonrpc":');
        final parseError = await session.nextResponse();
        expect(parseError['jsonrpc'], '2.0');
        expect(parseError['id'], isNull);
        expect((parseError['error'] as Map)['code'], -32700);

        // Non-object payloads and batch arrays: -32600 with a null id.
        for (final payload in <Object?>[
          'hello',
          [1, 2],
        ]) {
          await session.send(payload);
          final invalid = await session.nextResponse();
          expect(invalid['jsonrpc'], '2.0', reason: '$payload');
          expect(invalid['id'], isNull, reason: '$payload');
          expect((invalid['error'] as Map)['code'], -32600, reason: '$payload');
        }

        // A request that omits the jsonrpc member is invalid, not dispatched.
        await session.send({'id': 1, 'method': 'tools/list'});
        final noVersion = await session.nextResponse();
        expect(noVersion['id'], isNull);
        expect((noVersion['error'] as Map)['code'], -32600);

        // A valid notification is silent: the next answer belongs to the next
        // request, never to the notification.
        await session.send({'jsonrpc': '2.0', 'method': 'tools/list'});
        await session.send({'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'});
        expect((await session.nextResponse())['id'], 2);

        // params that are not an object: -32602, not an internal error.
        await session.send({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'tools/call',
          'params': <Object?>[],
        });
        final badParams = await session.nextResponse();
        expect(badParams['id'], 3);
        expect((badParams['error'] as Map)['code'], -32602);

        // A tool argument of the wrong type: -32602 from the typed extraction.
        await session.send(
          toolCallPayload(4, 'create_entity', {
            'name': 7,
            'archetype': 'entity',
          }),
        );
        final badArgument = await session.nextResponse();
        expect(badArgument['id'], 4);
        expect((badArgument['error'] as Map)['code'], -32602);

        // A nested field member of the wrong type is invalid params too: the
        // decoder casts `name`/`type`, so the shape is validated before it.
        await session.send(
          toolCallPayload(40, 'create_entity', {
            'name': 'Broken',
            'archetype': 'entity',
            'fields': [
              {'name': 7, 'type': 'String'},
            ],
          }),
        );
        final badField = await session.nextResponse();
        expect(badField['id'], 40);
        expect((badField['error'] as Map)['code'], -32602);

        // The same recursion for an object variant's name and fields.
        for (final variants in <Object?>[
          [
            {'name': 7, 'fields': <Object?>[]},
          ],
          [
            {
              'name': 'V',
              'fields': [
                {'name': 'x', 'type': 7},
              ],
            },
          ],
        ]) {
          await session.send(
            toolCallPayload(41, 'create_entity', {
              'name': 'BrokenUnion',
              'archetype': 'union',
              'variants': variants,
            }),
          );
          final badVariant = await session.nextResponse();
          expect(badVariant['id'], 41, reason: '$variants');
          expect(
            (badVariant['error'] as Map)['code'],
            -32602,
            reason: '$variants',
          );
        }

        // Invalid UTF-8 bytes are replaced and answered with -32700; the loop
        // keeps serving the next request instead of dying on the byte.
        await session.sendBytes([0xFF, 0xFE, 0x0A]);
        final utf8Error = await session.nextResponse();
        expect(utf8Error['id'], isNull);
        expect((utf8Error['error'] as Map)['code'], -32700);
        await session.send({'jsonrpc': '2.0', 'id': 5, 'method': 'tools/list'});
        expect((await session.nextResponse())['id'], 5);

        expect(await session.exit(), 0);
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );
  });

  group('workspace confinement', () {
    late Directory workdir;

    setUp(() async {
      workdir = await scratchProject(name: 'mcp_confinement');
    });

    test(
      'filesystem tools reject escapes and create nothing outside',
      () async {
        final session = await McpSession.start(workdir);
        addTearDown(() async {
          await session.kill();
        });
        final outside = await Directory.systemTemp.createTemp(
          'zorphy-mcp-outside-',
        );
        addTearDown(() => outside.delete(recursive: true));
        Link('${workdir.path}/escape-link').createSync(outside.path);

        Future<Map<String, dynamic>> call(
          Object? id,
          String tool,
          Map<String, Object?> arguments,
        ) async {
          await session.send(toolCallPayload(id, tool, arguments));
          final response = await session.nextResponse();
          expect(response['id'], id);
          return response['result'] as Map<String, dynamic>;
        }

        String textOf(Map<String, dynamic> result) =>
            ((result['content'] as List).single as Map)['text'] as String;

        // Lexical traversal.
        var result = await call(1, 'list_entities', {'directory': '..'});
        expect(result['isError'], isTrue);
        expect(textOf(result), contains('outside the workspace root'));

        // An absolute path elsewhere.
        result = await call(2, 'list_entities', {'directory': outside.path});
        expect(result['isError'], isTrue);
        expect(textOf(result), contains('outside the workspace root'));

        // A not-yet-existing file under a symlinked parent: rejected before
        // the directory (or anything in it) is created.
        result = await call(3, 'create_entity', {
          'name': 'Escaped',
          'archetype': 'entity',
          'outputDir': 'escape-link/entities',
        });
        expect(result['isError'], isTrue);
        expect(textOf(result), contains('outside the workspace root'));
        expect(outside.listSync(), isEmpty);

        // An inside path still works.
        result = await call(4, 'list_entities', {'directory': 'lib'});
        expect(result['isError'], isNot(true));

        expect(await session.exit(), 0);
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );

    test(
      'derived write targets and the remaining tools are confined',
      () async {
        final session = await McpSession.start(workdir);
        addTearDown(() async {
          await session.kill();
        });
        final outside = await Directory.systemTemp.createTemp(
          'zorphy-mcp-outside2-',
        );
        addTearDown(() => outside.delete(recursive: true));

        Future<Map<String, dynamic>> call(
          Object? id,
          String tool,
          Map<String, Object?> arguments,
        ) async {
          await session.send(toolCallPayload(id, tool, arguments));
          final response = await session.nextResponse();
          expect(response['id'], id, reason: tool);
          return response['result'] as Map<String, dynamic>;
        }

        String textOf(Map<String, dynamic> result) =>
            ((result['content'] as List).single as Map)['text'] as String;

        // A final write target under an inside directory: the enum file is a
        // link to the outside, so writing it would escape even though
        // `outputDir: out` itself is inside.
        Directory('${workdir.path}/out/enums').createSync(recursive: true);
        Link('${workdir.path}/out/enums/status.dart')
            .createSync('${outside.path}/status.dart');
        var result = await call(1, 'create_enum', {
          'name': 'Status',
          'values': ['ok'],
          'outputDir': 'out',
        });
        expect(result['isError'], isTrue);
        expect(File('${outside.path}/status.dart').existsSync(), isFalse);

        // The enum barrel (`index.dart`) is a derived write target too.
        Directory('${workdir.path}/out2/enums').createSync(recursive: true);
        Link('${workdir.path}/out2/enums/index.dart')
            .createSync('${outside.path}/index.dart');
        result = await call(2, 'create_enum', {
          'name': 'Other',
          'values': ['a'],
          'outputDir': 'out2',
        });
        expect(result['isError'], isTrue);
        expect(File('${outside.path}/index.dart').existsSync(), isFalse);

        // The entity file derived from a confined outputDir.
        Directory('${workdir.path}/out3/leak').createSync(recursive: true);
        Link('${workdir.path}/out3/leak/leak.dart')
            .createSync('${outside.path}/leak.dart');
        result = await call(3, 'create_entity', {
          'name': 'Leak',
          'archetype': 'entity',
          'outputDir': 'out3',
        });
        expect(result['isError'], isTrue, reason: '$result');
        expect(File('${outside.path}/leak.dart').existsSync(), isFalse);

        // add_field writes the existing entity file: a swapped link is caught.
        result = await call(4, 'create_entity', {
          'name': 'Grown',
          'archetype': 'entity',
          'outputDir': 'out4',
        });
        expect(result['isError'], isNot(true), reason: textOf(result));
        final grownFile = File('${workdir.path}/out4/grown/grown.dart');
        expect(grownFile.existsSync(), isTrue);
        grownFile.deleteSync();
        Link(grownFile.path).createSync('${outside.path}/grown.dart');
        result = await call(5, 'add_field', {
          'name': 'Grown',
          'outputDir': 'out4',
          'fields': [
            {'name': 'x', 'type': 'String'},
          ],
        });
        expect(result['isError'], isTrue);
        expect(File('${outside.path}/grown.dart').existsSync(), isFalse);

        // new_entity (more_tools.dart) no longer trusts a raw outputDir.
        result = await call(6, 'new_entity', {
          'name': 'Raw',
          'outputDir': '../${outside.uri.pathSegments.last}',
        });
        expect(result['isError'], isTrue);

        // create_entity_from_json no longer reads an arbitrary path.
        final outsideJson = File('${outside.path}/entity.json')
          ..writeAsStringSync('{"name":"FromJson"}');
        result = await call(7, 'create_entity_from_json', {
          'path': outsideJson.path,
        });
        expect(result['isError'], isTrue);
        expect(textOf(result), contains('outside the workspace root'));

        // validate / doctor no longer scan an arbitrary directory.
        for (final tool in ['validate', 'doctor']) {
          result = await call(8, tool, {'directory': outside.path});
          expect(result['isError'], isTrue, reason: tool);
          expect(textOf(result), contains('outside the workspace root'));
        }

        // new_entity validates its arguments: a non-string name is -32602,
        // not an isError tool result with a raw cast message.
        await session.send(toolCallPayload(9, 'new_entity', {'name': 7}));
        final badName = await session.nextResponse();
        expect(badName['id'], 9);
        expect((badName['error'] as Map)['code'], -32602);

        // An omitted outputDir is confined too: a workspace `lib` linked
        // outside must not redirect the default write.
        Link('${workdir.path}/lib').createSync(outside.path);
        result = await call(10, 'create_enum', {
          'name': 'Defaulted',
          'values': ['x'],
        });
        expect(result['isError'], isTrue);
        expect(
          Directory('${outside.path}/src/domain/entities').existsSync(),
          isFalse,
        );

        // validate confines its scan root too: with the workspace `lib`
        // linked outside, the recursive scan would read the outside tree.
        result = await call(11, 'validate', <String, Object?>{});
        expect(result['isError'], isTrue);
        expect(textOf(result), contains('outside the workspace root'));

        expect(await session.exit(), 0);
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  });
}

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
