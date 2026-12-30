import 'dart:async';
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

    slowTest(
      'an unknown tool answers JSON-RPC invalid-params, not a drop',
      () async {
        final response = await request(workdir, {
          'jsonrpc': '2.0',
          'id': 4,
          'method': 'tools/call',
          'params': {'name': 'nope', 'arguments': <String, dynamic>{}},
        });
        expect(
          response['result'],
          isNull,
          reason: 'an unknown tool is a JSON-RPC error',
        );
        final error = response['error'] as Map<String, dynamic>;
        expect(error['code'], -32602);
        expect(error['message'], contains('Unknown tool: nope'));
      },
    );

    slowTest('a tool call with missing arguments answers invalid '
        'params', () async {
      final response = await request(workdir, {
        'jsonrpc': '2.0',
        'id': 5,
        'method': 'tools/call',
        'params': {'name': 'create_entity'},
      });
      final error = response['error'] as Map<String, dynamic>;
      expect(error['code'], -32602);
      expect(error['message'], contains('name'));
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

    slowTest('filesystem tools reject paths outside the workspace', () async {
      final outside = await Directory.systemTemp.createTemp(
        'zorphy_mcp_outside_',
      );
      addTearDown(() => outside.delete(recursive: true));
      // A small sibling (not the whole temp dir) so the pre-fix traversal
      // reads something bounded.
      final sibling = Directory(
        '${workdir.parent.path}/zorphy_mcp_sibling_'
        '${workdir.path.split('/').last}',
      )..createSync();
      addTearDown(() => sibling.delete(recursive: true));
      Link('${workdir.path}/escape-link').createSync(outside.path);

      // Lexical traversal: `..` from the workspace must not reach the sibling.
      final traversal = await callTool(
        workdir,
        'list_entities',
        arguments: {'directory': '../${sibling.path.split('/').last}'},
      );
      expect((traversal['result'] as Map<String, dynamic>)['isError'], isTrue);

      // An absolute path elsewhere is rejected the same way.
      final absolute = await callTool(
        workdir,
        'list_entities',
        arguments: {'directory': outside.path},
      );
      expect((absolute['result'] as Map<String, dynamic>)['isError'], isTrue);

      // A new file under a symlinked parent pointing outside: rejected
      // before anything is created there.
      final linked = await callTool(
        workdir,
        'create_entity',
        arguments: {
          'name': 'Escaped',
          'archetype': 'entity',
          'outputDir': 'escape-link/entities',
        },
      );
      expect((linked['result'] as Map<String, dynamic>)['isError'], isTrue);
      expect(
        outside.listSync(),
        isEmpty,
        reason: 'a rejected path creates nothing, not even the parent',
      );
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

  // Issue #1114: the stdio loop owns its subscription (errors and EOF end the
  // server cleanly), internal failures never leak their details into a
  // JSON-RPC payload, and a spawned build is bounded and fully drained.
  group('stdio and process lifecycle', () {
    late Directory workdir;

    setUp(() async {
      workdir = await scratchProject(name: 'mcp_probe');
    });

    Future<Process> startServer() => Process.start('dart', [
      '--packages=$zorphyRoot/.dart_tool/package_config.json',
      'run',
      '$zorphyRoot/bin/zorphy_mcp_server.dart',
    ], workingDirectory: workdir.path);

    slowTest(
      'invalid UTF-8 bytes answer a parse error and never kill the loop',
      () async {
        final process = await startServer();
        final stderrText = StringBuffer();
        process.stderr.transform(utf8.decoder).listen(stderrText.write);
        final lines = StreamIterator(
          process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter()),
        );
        // 0xFF is never a valid UTF-8 lead byte: the malformed decoder
        // replaces it instead of ending the stream.
        process.stdin.add([0xFF, 0xFE, 0x0A]);
        await process.stdin.flush();

        expect(await lines.moveNext(), isTrue);
        final parseError = jsonDecode(lines.current) as Map<String, dynamic>;
        expect(parseError['id'], isNull);
        expect((parseError['error'] as Map)['code'], -32700);

        // The loop still serves the next request.
        process.stdin.writeln(
          '{"jsonrpc":"2.0","id":10,"method":"tools/list"}',
        );
        await process.stdin.flush();
        expect(await lines.moveNext(), isTrue);
        expect(jsonDecode(lines.current), containsPair('id', 10));

        await process.stdin.close();
        expect(await process.exitCode.timeout(const Duration(seconds: 120)), 0);
        expect(stderrText.toString(), isNot(contains('Unhandled exception')));
      },
    );

    slowTest(
      'a broken stdout is reported and ends the session cleanly',
      () async {
        // The child's stdout is closed before the server starts, so its first
        // response write fails. The queue's error handler reports it on
        // stderr and ends the session; before, the failure escaped as an
        // unhandled async error and the process died 255.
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

        // fold completes when the stream is done, so the assertion never
        // races process exit.
        final stderrText = process.stderr
            .transform(utf8.decoder)
            .fold<StringBuffer>(
              StringBuffer(),
              (buffer, chunk) => buffer..write(chunk),
            );
        process.stdin.writeln('{"jsonrpc":"2.0","id":1,"method":"tools/list"}');
        await process.stdin.flush();
        // stdin stays open: the output failure alone must end the session.
        expect(
          await process.exitCode.timeout(const Duration(seconds: 120)),
          isNot(0),
          reason: 'a broken stdout is a failure, not a clean shutdown',
        );
        expect(
          (await stderrText).toString(),
          contains('queued request failed'),
          reason: 'the queue error is reported, never swallowed',
        );
      },
    );

    slowTest('requests queued before stdin closes still answer', () async {
      final process = await startServer();
      final lines = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      final first = lines.first;
      process.stdin.writeln('{"jsonrpc":"2.0","id":21,"method":"tools/list"}');
      await process.stdin.flush();
      // EOF right behind the request: the queued call must still be handled
      // before the server exits.
      await process.stdin.close();

      final line = await first.timeout(const Duration(seconds: 120));
      expect(line, contains('"id":21'));
      expect(await process.exitCode.timeout(const Duration(seconds: 120)), 0);
    });

    slowTest('params that are not an object answer invalid params', () async {
      final response = await request(workdir, {
        'jsonrpc': '2.0',
        'id': 11,
        'method': 'tools/call',
        'params': <dynamic>[],
      });
      final error = response['error'] as Map<String, dynamic>;
      expect(error['code'], -32602);
    });

    slowTest(
      'doctor reports the Dart SDK version without host details',
      () async {
        final text = resultText(await callTool(workdir, 'doctor'));
        final dartLine = text
            .split('\n')
            .firstWhere((line) => line.startsWith('Dart: '));
        final sdkVersion = Platform.version.split(' ').first;
        expect(dartLine, 'Dart: $sdkVersion');
        expect(dartLine, isNot(contains(Platform.operatingSystem)));
        expect(dartLine, isNot(contains('on "')));
      },
    );
  });

  group('process helper', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('zorphy_proc_');
      addTearDown(() => tmp.delete(recursive: true));
    });

    Future<File> writeScript(String name, String body) async {
      final file = File('${tmp.path}/$name.dart');
      await file.writeAsString(body);
      return file;
    }

    test(
      'captures both streams through exit and reports the exit code',
      () async {
        final script = await writeScript('probe', '''
import 'dart:io';

void main() {
  stdout.writeln('out-line');
  stderr.writeln('err-line');
  exit(3);
}
''');
        final result = await runProcessCapturingOutput('dart', [
          script.path,
        ], timeout: const Duration(minutes: 2));
        expect(result.exitCode, 3);
        expect(result.output, contains('out-line'));
        expect(result.output, contains('err-line'));
      },
    );

    test('a descendant holding the pipes truncates the drain', () async {
      final script = await writeScript('orphan', '''
import 'dart:io';

Future<void> main() async {
  await Process.start('sleep', ['20'], mode: ProcessStartMode.inheritStdio);
  stdout.writeln('parent done');
  exit(0);
}
''');
      final stopwatch = Stopwatch()..start();
      final result = await runProcessCapturingOutput('dart', [
        script.path,
      ], timeout: const Duration(minutes: 2));
      stopwatch.stop();
      expect(result.exitCode, 0);
      expect(result.output, contains('parent done'));
      // The orphan keeps the inherited pipes open for ~20s; the call must
      // return on the bounded drain instead of waiting for it.
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 18)));
    });

    test('kills a child that outlives the timeout', () async {
      final script = await writeScript('sleeper', '''
import 'dart:io';

void main() {
  sleep(const Duration(seconds: 60));
}
''');
      final stopwatch = Stopwatch()..start();
      await expectLater(
        runProcessCapturingOutput('dart', [
          script.path,
        ], timeout: const Duration(seconds: 2)),
        throwsA(isA<StateError>()),
      );
      stopwatch.stop();
      // The call returned because the child was killed, not because the
      // 60-second sleep finished.
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 45)));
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
