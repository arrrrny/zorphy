// In-process coverage for the MCP server barrel and its part files.
//
// The stdio suites in `zorphy_mcp_server_test.dart` drive the real server as a
// child process. That is the right shape for a client-visible contract, but a
// child VM is invisible to `dart test --coverage`: the parent isolate is the
// only thing measured. This suite runs the SAME `main` entrypoint inside the
// test isolate through `IOOverrides` (fake stdin/stdout/stderr), so the stdio
// loop, the JSON-RPC envelopes and every tool body are measured, and asserts
// the exact lines the loop writes for each request.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/mcp/zorphy_mcp_server.dart' as server;
import 'package:zorphy/src/version.dart';

void main() {
  group('in-process stdio loop', () {
    late Directory workdir;

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_mcp_inproc_');
      // The MCP workspace root is injectable for exactly this: `Directory`
      // `.current` is process-wide, so changing it here would race every
      // suite running in another isolate of the same process. The override
      // is isolate-local, so it points the tools at the scratch project
      // without touching this checkout or any concurrent suite.
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
    });

    /// Runs the server's own `main` over [lines] and returns what it wrote to
    /// stdout and stderr.
    Future<({String out, String err})> run(
      Iterable<String> lines, {
      Object? stdinError,
    }) async {
      final stdin = _ScriptedStdin(lines, error: stdinError);
      final out = _CapturedStdout();
      final err = _CapturedStdout();
      await IOOverrides.runZoned(
        () => server.main(const <String>[]),
        stdin: () => stdin,
        stdout: () => out,
        stderr: () => err,
      );
      await out.close();
      await err.close();
      return (out: out.text, err: err.text);
    }

    test('a broken stdin stream ends the session cleanly', () async {
      final result = await run(const [], stdinError: StateError('pipe broke'));
      expect(
        result.err,
        contains('stdin stream failed: Bad state: pipe broke'),
      );
      expect(
        result.out,
        isEmpty,
        reason: 'nothing was requested, nothing answered',
      );
    });

    test(
      '--version identifies the server and returns before the loop',
      () async {
        final out = _CapturedStdout();
        final err = _CapturedStdout();
        await IOOverrides.runZoned(
          () => server.main(const ['--version']),
          stdout: () => out,
          stderr: () => err,
        );
        await out.close();
        await err.close();
        expect(out.text.trim(), 'Zorphy MCP Server v$packageVersion');
        expect(
          err.text,
          isEmpty,
          reason: 'the version path never starts a loop',
        );
      },
    );

    test('serves protocol methods, notifications, and malformed input', () async {
      final result = await run([
        '{"jsonrpc":"2.0","id":1,"method":"initialize"}',
        '{"jsonrpc":"2.0","method":"notifications/initialized"}',
        '{"jsonrpc":"2.0","id":2,"method":"tools/list"}',
        // An id-bearing request for a notification-named method is a request:
        // it must answer an envelope, not a bare `{}`.
        '{"jsonrpc":"2.0","id":3,"method":"notifications/initialized"}',
        '{"jsonrpc":"2.0","id":4,"method":"nope"}',
        // Every invalid-request shape, each answered with a null id where the
        // request's own id cannot be trusted.
        '{"jsonrpc":"1.0","id":5,"method":"initialize"}',
        '{"jsonrpc":"2.0","id":{"nested":1},"method":"initialize"}',
        '{"jsonrpc":"2.0","id":6}',
        '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":7}',
        '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":null}',
        '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":[]}',
        '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":42}}',
        '{"jsonrpc":"2.0","id":11,"method":"tools/call",'
            '"params":{"name":"list_entities","arguments":"nope"}}',
        // Not JSON at all, JSON that is not a request object, blank lines.
        'not json',
        '[]',
        '',
      ]);
      final parsed = responses(result.out);

      expect(
        (parsed.byId[1]!['result'] as Map)['protocolVersion'],
        '2024-11-05',
      );
      expect((parsed.byId[2]!['result'] as Map)['tools'] as List, isNotEmpty);
      expect(parsed.byId[3]!['result'], isEmpty);
      expect((parsed.byId[4]!['error'] as Map)['code'], -32601);
      for (final id in [6, 7, 8, 9, 10, 11]) {
        expect(
          (parsed.byId[id]!['error'] as Map)['code'],
          id == 6 ? -32600 : -32602,
          reason: 'id $id',
        );
      }
      // The null-id answers: the invalid jsonrpc, the untrusted id, the parse
      // error and the non-object request.
      expect([
        for (final response in parsed.unattributed)
          (response['error'] as Map)['code'],
      ], unorderedEquals([-32600, -32600, -32700, -32600]));
      // The notification is work without an answer: nothing was written for
      // it, and nothing for a blank line either.
      expect(
        parsed.byId.keys,
        unorderedEquals([1, 2, 3, 4, 6, 7, 8, 9, 10, 11]),
      );
      expect(result.err, contains('starting'));
      expect(result.err, isNot(contains('Unhandled exception')));
    });

    test('every declared tool runs end to end in the workspace', () async {
      await File('${workdir.path}/probe.json').writeAsString(
        jsonEncode({
          'name': 'FromJson',
          'archetype': 'value',
          'fields': [
            {'name': 'label', 'type': 'String'},
          ],
        }),
      );
      final result = await run([
        // A dry run writes nothing and labels the path as a preview.
        _call(10, 'create_entity', {
          'name': 'Preview',
          'archetype': 'entity',
          'dryRun': true,
        }),
        _call(11, 'create_entity', {
          'name': 'Probe',
          'archetype': 'entity',
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
        }),
        // A union with string-form and object-form variants.
        _call(12, 'create_entity', {
          'name': 'Shape',
          'archetype': 'union',
          'variants': [
            'Circle:radius:double',
            {
              'name': 'Square',
              'fields': [
                {'name': 'side', 'type': 'double'},
              ],
            },
          ],
        }),
        _call(13, 'create_enum', {
          'name': 'Color',
          'values': ['red', 'green'],
        }),
        _call(14, 'add_field', {
          'name': 'Probe',
          'fields': [
            {'name': 'extra', 'type': 'int'},
          ],
        }),
        _call(15, 'new_entity', {'name': 'Quick'}),
        _call(16, 'create_entity_from_json', {'path': 'probe.json'}),
        _call(17, 'list_entities', {}),
        _call(18, 'migrate_v3', {'path': '.'}),
        _call(19, 'validate', {'directory': '.'}),
        _call(20, 'doctor', {'directory': '.'}),
        // No pubspec here: the spawned build_runner fails fast and the
        // failure is a bounded, fully drained tail.
        _call(21, 'build', {}),
        // An arguments-less call reaches the tool's default directory.
        '{"jsonrpc":"2.0","id":22,"method":"tools/call",'
            '"params":{"name":"list_entities"}}',
      ]);
      final parsed = responses(result.out);

      String text(int id) =>
          (((parsed.byId[id]!['result'] as Map)['content'] as List).single
                  as Map)['text']
              as String;
      bool isError(int id) =>
          (parsed.byId[id]!['result'] as Map)['isError'] == true;

      expect(text(10), startsWith('Would create entity: Preview'));
      expect(text(11), startsWith('Created entity: Probe'));
      expect(text(12), startsWith('Created union: Shape'));
      expect(text(13), contains('Created enum: Color'));
      expect(text(14), contains('field(s) to Probe'));
      expect(text(15), contains('Path:'));
      expect(text(16), startsWith('Created value: FromJson'));
      expect(text(17), contains('Probe'));
      expect(isError(18), isFalse);
      expect(isError(19), isFalse);
      // This workspace is deliberately not clean (no pubspec, ungenerated
      // parts), so the finding is asserted by name: a clean answer would not
      // carry it, and the old anyOf('problem' | 'No problems') matched both.
      expect(text(19), contains('pubspec.yaml not found'), reason: text(19));
      expect(text(20), contains('Health:'));
      expect(isError(21), isTrue, reason: 'no pubspec means the build fails');
      expect(isError(22), isNot(true));
      for (final id in [10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20]) {
        expect(isError(id), isFalse, reason: 'tool $id: ${text(id)}');
      }
    });

    test('bad tool arguments are answered, never dropped requests', () async {
      await File('${workdir.path}/array.json')
          .writeAsString('["not", "an", "object"]');
      await File('${workdir.path}/blocked-file').writeAsString('');
      // A clean project so the default-directory calls reach their
      // no-issues branches.
      await File('${workdir.path}/pubspec.yaml').writeAsString('''
name: probe
environment:
  sdk: ^3.9.0
dependencies:
  zorphy: any
  zorphy_annotation: any
dev_dependencies:
  build_runner: any
''');
      final result = await run([
        _call(30, 'create_entity', {}),
        _call(31, 'create_entity', {'name': 'X', 'archetype': 'bogus'}),
        _call(32, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'fields': 'nope',
        }),
        _call(33, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'fields': [
            {'name': 1, 'type': 'String'},
          ],
        }),
        _call(34, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'variants': [42],
        }),
        _call(35, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'variants': [
            {'name': 'A', 'fields': 'nope'},
          ],
        }),
        _call(36, 'create_enum', {
          'name': 'E',
          'values': [1],
        }),
        _call(37, 'add_field', {'name': 'Probe'}),
        _call(38, 'new_entity', {'name': 42}),
        // Confinement escapes are ArgumentErrors: a tool result, not -32602.
        _call(39, 'list_entities', {'directory': '../escape'}),
        _call(40, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'outputDir': '../escape',
        }),
        _call(41, 'create_entity_from_json', {'path': 'missing.json'}),
        _call(42, 'migrate_v3', {}),
        // The unknown tool is a JSON-RPC -32602 invalid params (the MCP fix),
        // not a tool result.
        _call(43, 'no_such_tool', {}),
        // Optional-argument type errors: each reader rejects a wrong type.
        _call(44, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'principalKey': 42,
        }),
        _call(45, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'dryRun': 'yes',
        }),
        _call(46, 'create_enum', {'name': 'E', 'values': 'nope'}),
        // A variant string without a name part is a decoder error, not a
        // protocol error: it reaches `variantDefinitions` after validation.
        _call(47, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'variants': [':x'],
        }),
        _call(48, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'fields': [
            {'name': 'x', 'type': 1},
          ],
        }),
        // Creator failures are tool results carrying the reason.
        _call(49, 'add_field', {
          'name': 'NoSuchEntity',
          'fields': [
            {'name': 'x', 'type': 'String'},
          ],
        }),
        _call(50, 'new_entity', {'name': ''}),
        // A JSON document that is not an object.
        _call(51, 'create_entity_from_json', {'path': 'array.json'}),
        _call(52, 'migrate_v3', {'path': 'no-such-dir', 'apply': true}),
        // Field and variant entries that are not objects.
        _call(53, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'fields': [42],
        }),
        _call(54, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'variants': [
            {'fields': <Object?>[]},
          ],
        }),
        _call(55, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'variants': [
            {
              'name': 'A',
              'fields': [42],
            },
          ],
        }),
        // A required array that is absent.
        _call(56, 'create_enum', {'name': 'E'}),
        // A FILE where the output directory should be: the creators catch
        // the I/O failure and report it.
        _call(57, 'create_entity', {
          'name': 'X',
          'archetype': 'entity',
          'outputDir': 'blocked-file',
        }),
        _call(58, 'create_enum', {
          'name': 'E',
          'values': ['a'],
          'outputDir': 'blocked-file',
        }),
        _call(59, 'new_entity', {'name': 'X', 'outputDir': 'blocked-file'}),
        // The directory arguments default to the server's workspace.
        _call(60, 'validate', {}),
        _call(61, 'doctor', {}),
      ]);
      final parsed = responses(result.out);

      final invalidParams = <int>[];
      for (final id in [
        30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, //
        44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59,
      ]) {
        final response = parsed.byId[id]!;
        final error = response['error'] as Map?;
        if (error != null) {
          invalidParams.add(id);
          expect(error['code'], -32602, reason: 'id $id');
          expect(
            error['message'],
            startsWith('Invalid params'),
            reason: 'id $id',
          );
        } else {
          final part = ((response['result'] as Map)['content'] as List).single;
          expect((part as Map)['text'], startsWith('Error:'), reason: 'id $id');
        }
      }
      // Bad argument shapes are protocol errors; confinement, filesystem and
      // creator failures are tool results. Both classes are answered.
      expect(invalidParams, isNotEmpty);
      expect(invalidParams, isNot(contains(39)));
      expect(invalidParams, isNot(contains(41)));
      // id 43 is an unknown tool: per the MCP fix it is a -32602 invalid
      // params (not a tool result), so it is expected in invalidParams now.
      expect(invalidParams, contains(43));
      expect(invalidParams, isNot(contains(57)));
      expect(invalidParams, isNot(contains(58)));
      expect(invalidParams, isNot(contains(59)));

      // The default-directory calls reach a clean project.
      String text(int id) =>
          ((((parsed.byId[id]!['result'] as Map)['content'] as List).single
                  as Map)['text']
              as String);
      expect(text(60), contains('No problems found'));
      expect(text(61), contains('Health:'));
    });

    test('the workspace confinement refuses every escape shape', () {
      final root = workdir.path;
      final outside = Directory.systemTemp.createTempSync('zorphy_outside_');
      addTearDown(() => outside.delete(recursive: true));
      Directory('$root/inner').createSync();
      Link('$root/escape').createSync(outside.path);

      // Inside: a relative path, the root itself, and an absolute path.
      expect(server.confineWorkspacePath('inner', argument: 'p'), isNotEmpty);
      expect(
        server.confineWorkspacePath('.', argument: 'p'),
        Directory(root).resolveSymbolicLinksSync(),
      );
      expect(
        server.confineWorkspacePath('$root/inner/a.dart', argument: 'p'),
        '${Directory(root).resolveSymbolicLinksSync()}/inner/a.dart',
      );

      // Outside lexically, outside absolutely, and through a symlink.
      expect(
        () => server.confineWorkspacePath('../x', argument: 'p'),
        throwsArgumentError,
      );
      expect(
        () => server.confineWorkspacePath(outside.path, argument: 'p'),
        throwsArgumentError,
      );
      expect(
        () => server.confineWorkspacePath('escape/x.dart', argument: 'p'),
        throwsArgumentError,
      );
      // A dangling symlink is followed by its written target: once created,
      // a write through it would escape, so it is refused now.
      Link('$root/dangling').createSync('${outside.path}/not-yet');
      expect(
        () => server.confineWorkspacePath('dangling', argument: 'p'),
        throwsArgumentError,
      );
      // The same with a RELATIVE target, which is resolved against the
      // link's own directory.
      Link('$root/rel-dangling').createSync('../escape-target');
      expect(
        () => server.confineWorkspacePath('rel-dangling', argument: 'p'),
        throwsArgumentError,
      );
      // A link cycle terminates instead of recursing forever.
      Link('$root/cycle-a').createSync('cycle-b');
      Link('$root/cycle-b').createSync('cycle-a');
      expect(server.confineWorkspacePath('cycle-a', argument: 'p'), isNotEmpty);
      // Not a path at all.
      expect(
        () => server.confineWorkspacePath(42, argument: 'p'),
        throwsA(isA<Exception>()),
      );
      expect(
        () => server.confineWorkspacePath('', argument: 'p'),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('MCP protocol compliance (issue 1458)', () {
    late Directory workdir;
    late Directory outside;

    /// In-process stdio runner for this group (the first group scopes its own
    /// `run`; this one needs its own).
    Future<({String out, String err})> run(
      Iterable<String> lines, {
      Object? stdinError,
    }) async {
      final stdin = _ScriptedStdin(lines, error: stdinError);
      final out = _CapturedStdout();
      final err = _CapturedStdout();
      await IOOverrides.runZoned(
        () => server.main(const <String>[]),
        stdin: () => stdin,
        stdout: () => out,
        stderr: () => err,
      );
      await out.close();
      await err.close();
      return (out: out.text, err: err.text);
    }

    setUp(() async {
      workdir = await Directory.systemTemp.createTemp('zorphy_proto_');
      outside = await Directory.systemTemp.createTemp('zorphy_proto_out_');
      server.workspaceRootOverride = workdir.path;
    });

    tearDown(() async {
      server.workspaceRootOverride = null;
      await workdir.delete(recursive: true);
      await outside.delete(recursive: true);
    });

    /// Runs initialize + one tool call and returns that call's response.
    Future<Map<String, dynamic>> call(
      int id,
      String tool,
      Map<String, dynamic> args,
    ) async {
      final result = await run([
        _call(1, 'initialize', {}),
        _call(id, tool, args),
      ]);
      return responses(result.out).byId[id]!;
    }

    test('ping returns a result instead of -32601 Method not found', () async {
      // `ping` is a JSON-RPC method, not a tool: send it as a method, not a
      // tools/call.
      final result = await run([
        _call(1, 'initialize', {}),
        '{"jsonrpc":"2.0","id":2,"method":"ping"}',
      ]);
      final ping = responses(result.out).byId[2]!;
      expect(ping['error'], isNull, reason: ping.toString());
      expect(ping['result'], isEmpty, reason: 'ping result is an empty object');
    });

    test(
      'a cancelled request id is dropped once and then released (no leak)',
      () async {
        // Regression for the _cancelledRequestIds leak (issue #1577):
        // notifications/cancelled adds the id and tools/call drops it, but
        // nothing ever removed it, so a repeat call with the same id was
        // dropped too and the set grew without bound. After the fix the id is
        // reclaimed when handled, so the second call executes the tool.
        final result = await run([
          _call(1, 'initialize', {}),
          '{"jsonrpc":"2.0","method":"notifications/cancelled",'
              '"params":{"requestId":7}}',
          _call(7, 'doctor', {'directory': workdir.path}),
          _call(7, 'doctor', {'directory': workdir.path}),
        ]);
        final id7 = <Map<String, dynamic>>[];
        for (final line in const LineSplitter().convert(result.out)) {
          final resp = jsonDecode(line) as Map<String, dynamic>;
          if (resp['id'] == 7) id7.add(resp);
        }
        expect(
          id7,
          hasLength(2),
          reason: 'both calls with id 7 must be answered: ${result.out}',
        );
        // The first (cancelled) call is dropped: an empty result object.
        expect(
          id7[0]['result'],
          isEmpty,
          reason: 'the cancelled call must be dropped: ${id7[0]}',
        );
        // The repeat call must EXECUTE the tool now that the id is released —
        // a non-empty result or a JSON-RPC error, never the dropped {}.
        final second = id7[1];
        final secondResult = second['result'];
        final executed =
            second.containsKey('error') ||
            (secondResult is Map && (secondResult as Map).isNotEmpty);
        expect(
          executed,
          isTrue,
          reason: 'repeat call with the released id must execute, got: $second',
        );
      },
    );

    test(
      'an unknown tool returns JSON-RPC -32602, not an isError tool result',
      () async {
        final resp = await call(2, 'definitely_not_a_tool', {});
        expect(
          resp['result'],
          isNull,
          reason: 'unknown tool is a JSON-RPC error',
        );
        expect((resp['error'] as Map)['code'], -32602);
      },
    );

    test('a malformed create_entity indexes spec returns JSON-RPC -32602, not isError', () async {
      final resp = await call(1001, 'create_entity', {
        'name': 'BadIndex',
        'archetype': 'entity',
        'fields': [
          {'name': 'id', 'type': 'String'},
        ],
        'indexes': ['id,id'],
      });
      expect(
        resp['result'],
        isNull,
        reason: 'malformed index params are a JSON-RPC error, not an isError result',
      );
      expect((resp['error'] as Map)['code'], -32602);
    });

    test('notifications/cancelled is accepted and a cancelled call is not executed', () async {
      final result = await run([
        _call(1, 'initialize', {}),
        '{"jsonrpc":"2.0","method":"notifications/cancelled",'
            '"params":{"requestId":2}}',
        _call(2, 'create_entity', {
          'name': 'Cancelled',
          'archetype': 'entity',
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
        }),
      ]);
      final parsed = responses(result.out);
      expect(parsed.byId.containsKey(2), isTrue);
      final resp = parsed.byId[2]!;
      // The cancelled call returns an empty result and must NOT have run the
      // tool (a real create returns a text result with "Created").
      expect(resp['result'], isEmpty, reason: 'cancelled call not executed');
    });

    test(
      'create_entity without archetype defaults to entity (CLI parity)',
      () async {
        final resp = await call(2, 'create_entity', {
          'name': 'NoArch',
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
        });
        expect(resp['error'], isNull, reason: resp.toString());
        expect(_resultText(resp), contains('Created'));
      },
    );

    test(
      'create_entity exposes indexes/subtypes/generateSubtypes and writes them',
      () async {
        final resp = await call(2, 'create_entity', {
          'name': 'Indexed',
          'archetype': 'entity',
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
          'indexes': ['sellerId,channel:unique'],
          'subtypes': ['Special'],
          'generateSubtypes': true,
        });
        expect(resp['error'], isNull, reason: resp.toString());
        final text = _resultText(resp);
        expect(text, contains('Created'));
        // The generated file may live in a subtype subdirectory; use the path
        // the handler reported.
        final generatedPath = text
            .split('Path: ')
            .elementAt(1)
            .split('\n')
            .first;
        final generated = File(generatedPath).readAsStringSync();
        expect(
          generated,
          contains('ZorphyIndex'),
          reason: 'indexes must be emitted into the scaffold',
        );
        // The explicit subtype is generated into the output (base and/or a
        // subtype file); search the whole output tree for it.
        final outputDir = Directory(workdir.path);
        final specialGenerated = outputDir
            .listSync(recursive: true)
            .whereType<File>()
            .any(
              (f) =>
                  f.path.endsWith('.dart') &&
                  f.readAsStringSync().contains('Special'),
            );
        expect(
          specialGenerated,
          isTrue,
          reason:
              'explicit subtypes/generateSubtypes must generate the '
              'subtype (searched ${outputDir.path})',
        );
      },
    );

    test(
      'create_enum/add_field accept dryRun and a dry run writes nothing',
      () async {
        final enumResp = await call(2, 'create_enum', {
          'name': 'Color',
          'values': ['red', 'green'],
          'dryRun': true,
        });
        expect(enumResp['error'], isNull, reason: enumResp.toString());
        expect(
          File('${workdir.path}/lib/src/domain/entities/enums/color.dart')
              .existsSync(),
          isFalse,
          reason: 'a dry-run create_enum must not write',
        );

        // add_field dry run on an existing entity: create it for real first,
        // then dry-run an add and assert no new field was written.
        final createResp = await call(3, 'create_entity', {
          'name': 'Probe',
          'archetype': 'entity',
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
        });
        expect(createResp['error'], isNull, reason: createResp.toString());
        final probePath = _resultText(createResp)
            .split('Path: ')
            .elementAt(1)
            .split('\n')
            .first;
        final addResp = await call(4, 'add_field', {
          'name': 'Probe',
          'fields': [
            {'name': 'extra', 'type': 'int'},
          ],
          'dryRun': true,
        });
        expect(addResp['error'], isNull, reason: addResp.toString());
        final probeFile = File(probePath);
        expect(probeFile.existsSync(), isTrue);
        expect(
          probeFile.readAsStringSync(),
          isNot(contains('extra')),
          reason: 'a dry-run add_field must not write the new field',
        );
      },
    );

    test('doctor confines a lib symlinked outside the workspace', () async {
      Link('${workdir.path}/lib').createSync(outside.path);
      final resp = await call(2, 'doctor', {'directory': workdir.path});
      final result = resp['result'] as Map;
      expect(result, isNotNull, reason: resp.toString());
      expect(
        result['isError'],
        isTrue,
        reason: 'doctor must confine a lib symlink pointing outside',
      );
      final text = _resultText(resp);
      expect(text, contains('outside the workspace root'), reason: text);
      expect(File('${outside.path}/marker').existsSync(), isFalse);
    });

    test(
      'list_entities lists a class annotated through an import prefix',
      () async {
        Directory('${workdir.path}/lib/src/domain/entities')
            .createSync(recursive: true);
        File('${workdir.path}/lib/src/domain/entities/prefixed.dart')
            .writeAsStringSync(
              "import 'zorphy_annotation/zorphy_annotation.dart' as z;\n"
              '@z.ZorphyEntity\nclass Prefixed {}\n',
            );
        final resp = await call(2, 'list_entities', {
          'directory': '${workdir.path}/lib/src/domain/entities',
        });
        final text = _resultText(resp);
        expect(
          text,
          contains('Prefixed'),
          reason: 'prefixed @z.ZorphyEntity must be listed: $text',
        );
      },
    );
  });
}

String _call(int id, String tool, Map<String, dynamic> arguments) =>
    jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': 'tools/call',
      'params': {'name': tool, 'arguments': arguments},
    });

/// The JSON-RPC responses the server wrote, split by whether they carry a
/// request id (a parse error or an untrusted id cannot be echoed).
({Map<int, Map<String, dynamic>> byId, List<Map<String, dynamic>> unattributed})
responses(String out) {
  final byId = <int, Map<String, dynamic>>{};
  final unattributed = <Map<String, dynamic>>[];
  for (final line in const LineSplitter().convert(out)) {
    final response = jsonDecode(line) as Map<String, dynamic>;
    final id = response['id'];
    if (id == null) {
      unattributed.add(response);
      continue;
    }
    expect(byId.containsKey(id), isFalse, reason: 'id $id answered twice');
    byId[id as int] = response;
  }
  return (byId: byId, unattributed: unattributed);
}

/// The single text content of a tool result, safely extracted from the
/// JSON-decoded envelope (whose content list is `List<dynamic>`, not
/// `List<Map<String,dynamic>>`, so a typed cast would throw at runtime).
String _resultText(Map<String, dynamic> resp) {
  final content = (resp['result'] as Map)['content'] as List;
  return (content.single as Map)['text'] as String;
}

/// A [Stdin] over a fixed script of lines (optionally failing at the end),
/// installed through [IOOverrides].
class _ScriptedStdin extends Stream<List<int>> implements Stdin {
  _ScriptedStdin(Iterable<String> lines, {Object? error})
    : _source = Stream<List<int>>.multi((controller) {
        for (final line in lines) {
          controller.add(utf8.encode('$line\n'));
        }
        if (error != null) controller.addError(error);
        unawaited(controller.close());
      });

  final Stream<List<int>> _source;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _source.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  // The server loop only reads the stream; the sync surface is unused.
  @override
  int readByteSync() => throw UnsupportedError('readByteSync');

  @override
  String? readLineSync({
    Encoding encoding = systemEncoding,
    bool retainNewlines = false,
  }) => throw UnsupportedError('readLineSync');

  @override
  bool get echoMode => true;

  @override
  set echoMode(bool echoMode) {}

  @override
  bool get echoNewlineMode => true;

  @override
  set echoNewlineMode(bool echoNewlineMode) {}

  @override
  bool get lineMode => true;

  @override
  set lineMode(bool lineMode) {}

  @override
  bool get hasTerminal => false;

  @override
  bool get supportsAnsiEscapes => false;
}

/// A [Stdout] that keeps what was written to it, installed through
/// [IOOverrides] so the server loop's own writes are asserted.
class _CapturedStdout implements Stdout {
  final StringBuffer _buffer = StringBuffer();

  String get text => _buffer.toString();

  @override
  Encoding encoding = utf8;

  @override
  String lineTerminator = '\n';

  @override
  bool get hasTerminal => false;

  @override
  int get terminalColumns => 80;

  @override
  int get terminalLines => 24;

  @override
  bool get supportsAnsiEscapes => false;

  @override
  IOSink get nonBlocking => this;

  @override
  void add(List<int> data) => _buffer.write(utf8.decode(data));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> get done async {}

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _buffer.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _buffer.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);
}
