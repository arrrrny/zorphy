// Coverage for the MCP tools that had no dedicated test: `create_enum`,
// `add_field`, `migrate_v3`, and the failure contract every tool shares.
//
// `test/cli/v3_cli_and_mcp_e2e_test.dart` already drives `tools/list`,
// `create_entity` and `list_entities` end to end; this file closes the rest of
// the advertised surface. Everything goes through the real server over stdio
// (see `test/support/mcp_harness.dart`), so a client-visible regression cannot
// hide behind a unit test.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/mcp_harness.dart';

/// The path a tool reports back (`  Path: <path>`).
String? reportedPath(String text) {
  for (final line in text.split('\n')) {
    final match = RegExp(r'Path:\s*(.+)').firstMatch(line);
    if (match != null) return match.group(1)!.trim();
  }
  return null;
}

void main() {
  group('create_enum', () {
    test('writes the enum and a barrel, and reports its path', () async {
      final root = await scratchProject();

      final response = await callTool(
        root,
        'create_enum',
        arguments: {
          'name': 'Mood',
          'values': ['calm', 'bright'],
        },
      );

      expect(response['error'], isNull);
      final text = resultText(response);
      expect(text, contains('Mood'));

      final path = reportedPath(text);
      expect(path, isNotNull, reason: 'the result names the file it wrote');
      final file = File(path!.startsWith('/') ? path : '${root.path}/$path');
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), contains('enum Mood'));
      final barrel = File('${file.parent.path}/index.dart');
      expect(
        barrel.existsSync(),
        isTrue,
        reason: 'the enum is added to the barrel',
      );
      expect(
        barrel.readAsStringSync(),
        contains("export '${file.uri.pathSegments.last}';"),
      );

      final listed = await callTool(root, 'list_entities');
      expect(resultText(listed), contains('Mood'));
    });

    test('a missing required argument fails with a message', () async {
      final root = await scratchProject();

      final response = await callTool(
        root,
        'create_enum',
        arguments: {
          'values': ['a'],
        },
      );

      // #1198: bad arguments are a protocol error (-32602), not a tool
      // result, so the envelope carries `error` and no `result`.
      final error = response['error'] as Map<String, dynamic>;
      expect(error['code'], -32602);
      expect(error['message'], contains('"name"'));
    });
  });

  group('add_field', () {
    test('appends fields to an existing scaffold', () async {
      final root = await scratchProject();

      final created = await callTool(
        root,
        'create_entity',
        arguments: {
          'name': 'Probe',
          'archetype': 'entity',
          'fields': [
            {'name': 'id', 'type': 'String'},
          ],
        },
      );
      final createdPath = reportedPath(resultText(created));
      expect(createdPath, isNotNull);

      final response = await callTool(
        root,
        'add_field',
        arguments: {
          'name': 'Probe',
          'fields': [
            {'name': 'count', 'type': 'int'},
          ],
        },
      );

      expect(response['error'], isNull);
      final file = File(
        createdPath!.startsWith('/')
            ? createdPath
            : '${root.path}/$createdPath',
      );
      final source = file.readAsStringSync();
      expect(source, contains('int get count;'));
      expect(source, contains('String get id;'));
    });
  });

  group('migrate_v3', () {
    test('a dry run reports without rewriting, then apply rewrites', () async {
      final root = await scratchProject();
      final legacy = File('${root.path}/lib/legacy.dart')
        ..createSync(recursive: true);
      const v2Source =
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          '\n'
          '@Zorphy(generateJson: true)\n'
          'abstract class \$Legacy {\n'
          '  String get id;\n'
          '}\n';
      legacy.writeAsStringSync(v2Source);

      final dry = await callTool(
        root,
        'migrate_v3',
        arguments: {'path': legacy.path, 'apply': false},
      );
      expect(dry['error'], isNull);
      expect(
        legacy.readAsStringSync(),
        v2Source,
        reason: 'a dry run must not touch the file',
      );

      final applied = await callTool(
        root,
        'migrate_v3',
        arguments: {'path': legacy.path, 'apply': true},
      );
      expect(applied['error'], isNull);
      expect(
        legacy.readAsStringSync(),
        isNot(contains('@Zorphy(')),
        reason: 'applying the codemod removes the v2 annotation',
      );
    });
  });

  group('failure contract', () {
    test('an unknown tool is reported, not silently ignored', () async {
      final root = await scratchProject();

      final response = await callTool(root, 'no_such_tool');

      expect(
        response['result'],
        isNull,
        reason: 'an unknown tool is a JSON-RPC error',
      );
      final error = response['error'] as Map<String, dynamic>;
      expect(error['code'], -32602);
      expect(error['message'], contains('Unknown tool: no_such_tool'));
    });

    test('add_field on a missing entity names the entity', () async {
      final root = await scratchProject();

      final response = await callTool(
        root,
        'add_field',
        arguments: {
          'name': 'Ghost',
          'fields': [
            {'name': 'x', 'type': 'int'},
          ],
        },
      );

      final text = resultText(response);
      expect(text, startsWith('Error:'));
      expect(text, contains('Ghost'));
    });

    test('a call outside a project root reports the missing project', () async {
      // No pubspec.yaml here: the harness's scratch project always creates one,
      // so this case builds its own bare directory (C-003).
      final bare = await Directory.systemTemp.createTemp('zorphy-mcp-bare-');
      addTearDown(() => bare.delete(recursive: true));

      final response = await callTool(bare, 'validate');

      expect(
        resultText(response),
        contains('pubspec.yaml not found'),
        reason:
            'C-003: a call outside a project root reports the missing project',
      );
    });
  });
}
