/// Zorphy v3 MCP server.
///
/// Deliberately NOT exposed over MCP:
///   * `watch` — a blocking file-watch loop that never returns a result;
///   * `self-update` — replaces the running binary mid-session.
///
/// Tool inputs select a zero-preset archetype and declarative identity/variant
/// data. All Dart source emission is delegated to the CLI's code_builder
/// pipeline; this server contains no source-string emitter.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:meta/meta.dart';

import '../cli/entity_creator.dart';
import '../cli/models/entity_config.dart';
import '../cli/services/doctor_service.dart';
import '../cli/services/project_validator.dart';
import '../migration/migrate_v3_runner.dart';
import '../utils/string_utils.dart';
import '../version.dart';
part 'zorphy_mcp_server/tools.dart';
part 'zorphy_mcp_server/tool_dispatch.dart';
part 'zorphy_mcp_server/entity_tools.dart';
part 'zorphy_mcp_server/definitions.dart';
part 'zorphy_mcp_server/json_helpers.dart';
part 'zorphy_mcp_server/more_tools.dart';

const String _version = packageVersion;

/// Singleton retained for compatibility with the original server lifecycle.
class SharedResources {
  static SharedResources? _instance;
  static bool _initializing = false;

  SharedResources._();

  static Future<SharedResources> get instance async {
    if (_instance != null) return _instance!;
    while (_initializing) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_instance != null) return _instance!;
    _initializing = true;
    try {
      return _instance = SharedResources._();
    } finally {
      _initializing = false;
    }
  }
}

Future<void> main(List<String> args) async {
  if (args.contains('--version')) {
    stdout.writeln('Zorphy MCP Server v$_version');
    return;
  }

  await SharedResources.instance;
  stderr.writeln('Zorphy MCP Server v$_version starting...');

  // Serialize request handling. The stdio listener fires an async callback per
  // input line; without serialization a second `tools/call` can run while the
  // first awaits file I/O, so `migrate_v3` could overwrite a getter an
  // `add_field` wrote between the migration's read and write. Chaining every
  // request onto one future makes each tool call atomic with respect to the
  // library files it reads and writes.
  var queue = Future<void>.value();
  final done = Completer<void>();

  // A broken stdin stream (an undecodable byte, a closed pipe) ends the
  // session; it must drain the queued requests and shut down cleanly instead
  // of escaping as an unhandled async error.
  void finish() {
    // Wait for the queued requests to settle, then complete. The queue can
    // carry an error (a stdout write that threw inside _processLine's catch
    // block); routing it through an error-aware chain keeps it from escaping
    // as an unhandled async error while the drain still happens.
    queue
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            stderr.writeln('queued request failed: $error\n$stack');
          },
        )
        .whenComplete(() {
          if (!done.isCompleted) done.complete();
        });
  }

  final subscription = stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line.trim().isEmpty) return;
          queue = queue.then((_) => _processLine(line));
        },
        onError: (Object error, StackTrace stack) {
          stderr.writeln('stdin stream failed: $error');
          finish();
        },
        onDone: finish,
        cancelOnError: true,
      );
  await done.future;
  await subscription.cancel();
}

Future<void> _processLine(String line) async {
  dynamic id;
  try {
    final request = jsonDecode(line);
    if (request is! Map<String, dynamic>) return;
    id = request['id'];
    final response = await _handleRequest(request);
    if (id != null) await _writeResponse(jsonEncode(response));
  } catch (error, stack) {
    // The details belong to the server log, never to the JSON-RPC payload:
    // a client sees a stable internal-error message, the operator sees why.
    stderr.writeln('Error: $error\n$stack');
    if (id != null) {
      await _writeResponse(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': id,
          'error': {'code': -32603, 'message': 'Internal error'},
        }),
      );
    }
  }
}

/// Writes one response line and flushes it.
///
/// The flush is what makes a broken stdout THIS request's failure: without it
/// the sink reports the write error to the event loop as an unhandled async
/// error and the queue never sees it, so `finish()`'s error handler could not
/// run. Awaiting the flush hands the error to the caller's future, and the
/// queue in `main` carries it to that handler.
Future<void> _writeResponse(String line) async {
  stdout.writeln(line);
  await stdout.flush();
}

Future<Map<String, dynamic>> _handleRequest(
  Map<String, dynamic> request,
) async {
  final method = request['method'] as String?;
  final id = request['id'];
  final params = request['params'] as Map<String, dynamic>?;

  switch (method) {
    case 'initialize':
      return _success(id, {
        'protocolVersion': '2024-11-05',
        'serverInfo': {'name': 'zorphy', 'version': _version},
        'capabilities': {'tools': <String, dynamic>{}},
      });
    case 'notifications/initialized':
      return <String, dynamic>{};
    case 'tools/list':
      return _success(id, {'tools': getTools()});
    case 'tools/call':
      final toolName = params?['name'] as String?;
      final arguments = params?['arguments'] as Map<String, dynamic>?;
      return _success(id, await _callTool(toolName, arguments));
    default:
      return _error(id, -32601, 'Method not found: $method');
  }
}
