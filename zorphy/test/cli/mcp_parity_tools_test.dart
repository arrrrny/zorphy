// Parity: every in-scope CLI command has an MCP twin.
//
// `watch` (blocking) and `self-update` (replaces the running binary) are
// deliberately absent — see specs/143-cli-mcp-coverage-parity/contracts/tool-catalog.md.
// Each test drives the real server over stdio in a throwaway project.

// Every test here drives the real MCP server over stdio, and several spawn
// `dart pub get` or a JIT compile of the analyzer-heavy CLI. Their wall time
// tracks host load, not the code under test: on the full gate's own suite run
// the from-json test overran the 30 s default and the build test overran its
// 2 min cap, while both finish in ~90 s or less on a quiet box. Same
// load-proof cap as test/cli/mcp_tools_test.dart.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../support/mcp_harness.dart';

String? _reportedPath(String text) {
  for (final line in text.split('\n')) {
    final match = RegExp(r'Path:\s*(.+)').firstMatch(line);
    if (match != null) return match.group(1)!.trim();
  }
  return null;
}

/// A project that can actually run the generator (build_runner present).
Future<Directory> _buildableProject() async {
  final root = await scratchProject();
  await File('${root.path}/pubspec.yaml').writeAsString(
    'name: scaffold_probe\n'
    'environment:\n'
    '  sdk: ^3.9.0\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: $zorphyRoot/../zorphy_annotation\n'
    'dev_dependencies:\n'
    '  zorphy:\n'
    '    path: $zorphyRoot\n'
    '  build_runner: ^2.4.0\n'
    'dependency_overrides:\n'
    '  zorphy_annotation:\n'
    '    path: $zorphyRoot/../zorphy_annotation\n',
  );
  final get = await Process.run('dart', [
    'pub',
    'get',
  ], workingDirectory: root.path);
  expect(get.exitCode, 0, reason: '${get.stderr}');
  return root;
}

void main() {
  group('new_entity (CLI: new)', () {
    test('quick-creates a minimal entity', () async {
      final root = await scratchProject();

      final response = await callTool(
        root,
        'new_entity',
        arguments: {'name': 'Task'},
      );

      expect(response['error'], isNull, reason: resultText(response));
      final path = _reportedPath(resultText(response));
      expect(path, isNotNull);
      final source = File(path!.startsWith('/') ? path : '${root.path}/$path')
          .readAsStringSync();
      expect(source, contains(r'class $Task'));
      expect(source, isNot(contains('@Zorphy(')));
    });
  });

  group('create_entity_from_json (CLI: from-json)', () {
    test('scaffolds from a JSON description', () async {
      final root = await scratchProject();
      final json = File('${root.path}/probe.json')
        ..writeAsStringSync(
          jsonEncode({
            'name': 'Ticket',
            'archetype': 'entity',
            'fields': [
              {'name': 'id', 'type': 'String'},
              {'name': 'title', 'type': 'String'},
            ],
          }),
        );

      final response = await callTool(
        root,
        'create_entity_from_json',
        arguments: {'path': json.path},
      );

      expect(response['error'], isNull, reason: resultText(response));
      final text = resultText(response);
      final path = _reportedPath(text);
      expect(path, isNotNull);
      final source = File(path!.startsWith('/') ? path : '${root.path}/$path')
          .readAsStringSync();
      expect(source, contains('String get title;'));
      expect(text, contains('2'));
    });
  });

  group('build (CLI: build)', () {
    test('generates the colocated part beside the entity', () async {
      final root = await _buildableProject();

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
      final createdPath = _reportedPath(resultText(created))!;
      final entityFile = File(
        createdPath.startsWith('/') ? createdPath : '${root.path}/$createdPath',
      );

      // The server runs a real build_runner build here; the harness's 120 s
      // default is not enough while the rest of the suite holds the box.
      final response = await callTool(root, 'build', timeoutSeconds: 240);

      expect(response['error'], isNull, reason: resultText(response));
      // The generator emits its part beside the library; the extension is the
      // builder's business (`.zorphy.dart` for the shared part, `.g.dart` for
      // the json layer), so assert a sibling artifact exists.
      final siblings = entityFile.parent
          .listSync()
          .whereType<File>()
          .map((file) => file.path)
          .where((path) => path != entityFile.path)
          .where((path) => path.endsWith('.dart'))
          .toList();
      expect(
        siblings,
        isNotEmpty,
        reason: 'build leaves a generated artifact beside the entity',
      );
    });
  });

  group('validate (CLI: validate)', () {
    test('a clean project reports no problems', () async {
      final root = await scratchProject();

      final response = await callTool(root, 'validate');

      expect(response['error'], isNull, reason: resultText(response));
      expect(resultText(response).toLowerCase(), contains('no problems'));
    });

    test('an entity without a principal key reports the problem', () async {
      final root = await scratchProject();
      final dir = Directory('${root.path}/lib/src/domain/entities/broken');
      await dir.create(recursive: true);
      await File('${dir.path}/broken.dart').writeAsString(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
        '\n'
        "@ZorphyEntity()\n"
        'abstract class \$Broken {\n'
        '  String get label;\n'
        '}\n',
      );

      final response = await callTool(root, 'validate');

      final text = resultText(response);
      expect(
        text.toLowerCase(),
        isNot(contains('no problems')),
        reason: 'a ZORPHY_E001 hierarchy must be reported',
      );
      expect(text.toLowerCase(), contains('broken'));
    });
  });

  group('doctor (CLI: doctor)', () {
    test('reports the toolchain and the project root', () async {
      final root = await scratchProject();

      final response = await callTool(root, 'doctor');

      expect(response['error'], isNull, reason: resultText(response));
      final text = resultText(response);
      expect(text, contains(root.path));
      expect(text.toLowerCase(), contains('dart'));
    });
  });
}
