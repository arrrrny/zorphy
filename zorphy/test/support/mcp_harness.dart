// Shared test support: drive the real MCP server the way a client does.
//
// Every MCP suite spawns `bin/zorphy_mcp_server.dart` and speaks line-delimited
// JSON-RPC 2.0 on stdio, with a throwaway project as the server's working
// directory — the same path an editor or an agent runtime takes. Two details are
// load-bearing and easy to get wrong:
//
//   * the script path must be ABSOLUTE (a relative `bin/…` does not exist inside
//     the scratch project, and the call then hangs until the test times out);
//   * `--packages` must point at the zorphy package config, or the script cannot
//     resolve `package:path` while running in another directory.
//
// Keeping the spawn in one place means a client-visible regression cannot hide
// behind a per-suite copy of the harness.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The zorphy package root (the parent of `test/`).
final String zorphyRoot = Directory.current.path;

/// A scratch project the server can scaffold into, removed on teardown.
Future<Directory> scratchProject({String name = 'scaffold_probe'}) async {
  final root = await Directory.systemTemp.createTemp('zorphy-mcp-');
  addTearDown(() => root.delete(recursive: true));
  await File('${root.path}/pubspec.yaml').writeAsString(
    'name: $name\n'
    'environment:\n'
    '  sdk: ^3.9.0\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: $zorphyRoot/../zorphy_annotation\n'
    '  zorphy:\n'
    '    path: $zorphyRoot\n'
    'dev_dependencies:\n'
    '  build_runner: ^2.4.0\n',
  );
  return root;
}

/// Calls [tool] on a fresh server process whose working directory is [workdir].
///
/// Returns the parsed JSON-RPC response. A failure is carried in the result's
/// text body (`Error: …`), never as a dropped connection — the contract the
/// suites assert.
Future<Map<String, dynamic>> callTool(
  Directory workdir,
  String tool, {
  Map<String, dynamic> arguments = const {},
  int timeoutSeconds = 120,
}) async {
  final process = await Process.start('dart', [
    '--packages=$zorphyRoot/.dart_tool/package_config.json',
    'run',
    '$zorphyRoot/bin/zorphy_mcp_server.dart',
  ], workingDirectory: workdir.path);

  final response = Completer<Map<String, dynamic>>();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (line) {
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

  final result = await response.future.timeout(
    Duration(seconds: timeoutSeconds),
  );
  process.kill();
  await process.exitCode;
  return result;
}

/// Sends one raw JSON-RPC [payload] to a fresh server in [workdir] and returns
/// its first parsed response.
Future<Map<String, dynamic>> request(
  Directory workdir,
  Map<String, dynamic> payload, {
  int timeoutSeconds = 120,
}) async {
  final process = await Process.start('dart', [
    '--packages=$zorphyRoot/.dart_tool/package_config.json',
    'run',
    '$zorphyRoot/bin/zorphy_mcp_server.dart',
  ], workingDirectory: workdir.path);

  final response = Completer<Map<String, dynamic>>();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (line) {
      if (!response.isCompleted) {
        response.complete(jsonDecode(line) as Map<String, dynamic>);
      }
    },
  );

  process.stdin.writeln(jsonEncode(payload));
  await process.stdin.flush();

  final result = await response.future.timeout(
    Duration(seconds: timeoutSeconds),
  );
  process.kill();
  await process.exitCode;
  return result;
}

/// The text body of a successful call.
String resultText(Map<String, dynamic> response) {
  final result = response['result'] as Map<String, dynamic>;
  final content = result['content'] as List;
  return (content.single as Map<String, dynamic>)['text'] as String;
}

/// The names the server advertises in `tools/list`.
Future<List<String>> advertisedTools(Directory workdir) async {
  final process = await Process.start('dart', [
    '--packages=$zorphyRoot/.dart_tool/package_config.json',
    'run',
    '$zorphyRoot/bin/zorphy_mcp_server.dart',
  ], workingDirectory: workdir.path);

  final response = Completer<Map<String, dynamic>>();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (line) {
      if (!response.isCompleted) {
        response.complete(jsonDecode(line) as Map<String, dynamic>);
      }
    },
  );

  process.stdin.writeln(
    jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'}),
  );
  await process.stdin.flush();

  final result = await response.future.timeout(const Duration(seconds: 180));
  process.kill();
  await process.exitCode;

  final tools = (result['result'] as Map<String, dynamic>)['tools'] as List;
  return [
    for (final tool in tools) (tool as Map<String, dynamic>)['name'] as String,
  ];
}

/// The source of a scaffolded entity at `lib/src/domain/entities/<snake>/<snake>.dart`.
String scaffoldedSource(Directory root, String snakeName) =>
    File('${root.path}/lib/src/domain/entities/$snakeName/$snakeName.dart')
        .readAsStringSync();
