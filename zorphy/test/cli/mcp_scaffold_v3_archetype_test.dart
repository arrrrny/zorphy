// The MCP server's `create_entity` must scaffold the v3 archetype surface.
//
// The server used to emit `@Zorphy(generateJson: …, generateCompareTo: …)` plus a
// `part '<name>.g.dart'` directive — the v2 class surface removed by #233 — so every
// entity it scaffolded failed `dart analyze` with `The name 'Zorphy' isn't a class`.
// These tests drive the real server over stdio and pin the emitted shape.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// Runs [tool] on a fresh server process whose working directory is [workdir].
Future<Map<String, dynamic>> _callTool(
  Directory workdir,
  String tool, {
  Map<String, dynamic> arguments = const {},
}) async {
  final packageConfig =
      '${Directory.current.path}/.dart_tool/package_config.json';
  final script = '${Directory.current.path}/bin/zorphy_mcp_server.dart';
  final process = await Process.start('dart', [
    '--packages=$packageConfig',
    'run',
    script,
  ], workingDirectory: workdir.path);

  final response = Completer<Map<String, dynamic>>();
  final buffer = StringBuffer();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (line) {
      buffer.writeln(line);
      if (!response.isCompleted) {
        response.complete(jsonDecode(line) as Map<String, dynamic>);
      }
    },
  );

  process.stdin.writeln(
    jsonEncode({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/call',
      'params': {'name': tool, 'arguments': arguments},
    }),
  );
  await process.stdin.flush();

  final result = await response.future.timeout(const Duration(seconds: 120));
  process.kill();
  await process.exitCode;
  return result;
}

/// The text the server reports back for a successful call.
String _text(Map<String, dynamic> response) {
  final result = response['result'] as Map<String, dynamic>;
  final content = result['content'] as List;
  return (content.single as Map<String, dynamic>)['text'] as String;
}

/// A scratch project the server can scaffold into.
Future<Directory> _project() async {
  final root = await Directory.systemTemp.createTemp('zorphy-mcp-scaffold-');
  addTearDown(() => root.delete(recursive: true));
  await File('${root.path}/pubspec.yaml').writeAsString(
    'name: scaffold_probe\n'
    'environment:\n'
    '  sdk: ^3.9.0\n',
  );
  return root;
}

String _emitted(Directory root) {
  final file = File('${root.path}/lib/src/domain/entities/probe/probe.dart');
  return file.readAsStringSync();
}

void main() {
  group('MCP create_entity — v3 archetype', () {
    test(
      'an entity with an id field emits @ZorphyEntity(principalKey: #id)',
      () async {
        final root = await _project();

        final response = await _callTool(
          root,
          'create_entity',
          arguments: {
            'name': 'Probe',
            'fields': [
              {'name': 'id', 'type': 'String'},
              {'name': 'name', 'type': 'String'},
            ],
          },
        );

        expect(response['error'], isNull, reason: _text(response));
        final source = _emitted(root);
        expect(source, contains('@ZorphyEntity(principalKey: #id)'));
        expect(source, contains("part 'probe.zorphy.dart';"));
      },
    );

    test(
      'the v2 surface is gone: no @Zorphy(, no toggles, no .g.dart part',
      () async {
        final root = await _project();

        await _callTool(
          root,
          'create_entity',
          arguments: {
            'name': 'Probe',
            'fields': [
              {'name': 'id', 'type': 'String'},
            ],
            'generateJson': true,
            'generateCompareTo': true,
            'nonSealed': true,
          },
        );

        final source = _emitted(root);
        expect(source, isNot(contains('@Zorphy(')));
        expect(source, isNot(contains('generateJson')));
        expect(source, isNot(contains('generateCompareTo')));
        expect(source, isNot(contains('nonSealed')));
        expect(source, isNot(contains('.g.dart')));
        expect(
          'part '.allMatches(source).length,
          1,
          reason: 'exactly one colocated .zorphy.dart part',
        );
      },
    );

    test('a sealed scaffold is a @ZorphyUnion', () async {
      final root = await _project();

      await _callTool(
        root,
        'create_entity',
        arguments: {
          'name': 'Probe',
          'sealed': true,
          'fields': [
            {'name': 'kind', 'type': 'String'},
          ],
        },
      );

      expect(_emitted(root), contains('@ZorphyUnion()'));
    });

    test('a scaffold with no identity field is a @ZorphyValue', () async {
      final root = await _project();

      await _callTool(
        root,
        'create_entity',
        arguments: {
          'name': 'Probe',
          'fields': [
            {'name': 'label', 'type': 'String'},
          ],
        },
      );

      expect(_emitted(root), contains('@ZorphyValue()'));
    });

    test('explicitSubTypes survive as a v3 argument', () async {
      final root = await _project();

      await _callTool(
        root,
        'create_entity',
        arguments: {
          'name': 'Probe',
          'explicitSubTypes': ['Child'],
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
        },
      );

      expect(_emitted(root), contains('explicitSubTypes: [\$Child]'));
    });

    test(
      'the scaffolded source analyzes clean in a resolved project',
      () async {
        final root = await _project();
        await File('${root.path}/pubspec.yaml').writeAsString(
          'name: scaffold_probe\n'
          'environment:\n'
          '  sdk: ^3.9.0\n'
          'dependencies:\n'
          '  zorphy_annotation:\n'
          '    path: ${Directory.current.path}/../zorphy_annotation\n',
        );
        final get = await Process.run('dart', [
          'pub',
          'get',
        ], workingDirectory: root.path);
        expect(get.exitCode, 0, reason: '${get.stderr}');

        await _callTool(
          root,
          'create_entity',
          arguments: {
            'name': 'Probe',
            'fields': [
              {'name': 'id', 'type': 'String'},
            ],
          },
        );

        final analyze = await Process.run('dart', [
          'analyze',
          'lib/src/domain/entities/probe/probe.dart',
        ], workingDirectory: root.path);
        final output = '${analyze.stdout}\n${analyze.stderr}';
        // The `.zorphy.dart` part only exists once build_runner has run, so a
        // missing-part URI is expected here. The v2 regression was an undefined
        // annotation instead, and that must never come back.
        expect(output, isNot(contains('creation_with_non_type')));
        expect(output, isNot(contains("isn't a class")));
      },
    );
  });

  group('MCP add_field — still finds every archetype form', () {
    test('appends a getter to an entity scaffold', () async {
      final root = await _project();

      await _callTool(
        root,
        'create_entity',
        arguments: {
          'name': 'Probe',
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
        },
      );
      final response = await _callTool(
        root,
        'add_field',
        arguments: {
          'name': 'Probe',
          'fields': [
            {'name': 'count', 'type': 'int'},
          ],
        },
      );

      expect(response['error'], isNull, reason: _text(response));
      expect(_emitted(root), contains('int get count;'));
    });
  });
}
