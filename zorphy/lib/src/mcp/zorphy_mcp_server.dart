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
    // still carry an unhandled error from a path that did not attach its own
    // handler; routing it through an error-aware chain keeps it from escaping
    // as an unhandled async error while the drain still happens.
    unawaited(
      queue
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stack) {
              stderr.writeln('queued request failed: $error\n$stack');
            },
          )
          .whenComplete(() {
            if (!done.isCompleted) done.complete();
          }),
    );
  }

  final subscription = stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line.trim().isEmpty) return;
          // The error handler is attached at chain time, not in finish(): a
          // rejected future whose handler arrives later is reported as an
          // unhandled async error (a broken stdout exits 255 while stdin is
          // still open). A failed request means stdout is gone, so end the
          // session instead of waiting for the client to close stdin.
          queue = queue.then(
            (_) => _processLine(line),
            onError: _endAfterWriteFailure,
          );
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
  Map<String, dynamic>? response;
  try {
    final request = jsonDecode(line);
    if (request is! Map<String, dynamic>) return;
    id = request['id'];
    response = await _handleRequest(request);
  } catch (error, stack) {
    // The details belong to the server log, never to the JSON-RPC payload:
    // a client sees a stable internal-error message, the operator sees why.
    stderr.writeln('Error: $error\n$stack');
    if (id != null) {
      response = {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': -32603, 'message': 'Internal error'},
      };
    }
  }
  // The -32603 envelope above answers a failed REQUEST. A failed WRITE is not
  // answered with another write: the second write to a broken stdout escapes
  // the sink as an unhandled zone error even though this future carries it
  // too. The queue's error handler reports it and ends the session instead.
  if (response != null && id != null) {
    await _writeResponse(jsonEncode(response));
  }
}

/// Writes one response line and flushes it.
///
/// The flush is what makes a broken stdout THIS request's failure: it hands
/// the write error to the caller's future, and the queue in `main` carries it
/// to the error handler attached when the request was chained.
Future<void> _writeResponse(String line) async {
  // The stdout sink can report a write failure as an uncaught error in the
  // zone that owns the sink instead of (or in addition to) this method's
  // future. The queue's handler owns the future; this zone guard owns the
  // report, which would otherwise terminate the process as an unhandled
  // exception (exit 255) with no message.
  await runZonedGuarded<Future<void>>(() async {
    stdout.writeln(line);
    await stdout.flush();
  }, _endAfterWriteFailure);
}

/// Reports a failed response write and ends the session.
///
/// A broken stdout cannot be recovered, and stdin's pending read cannot be
/// interrupted (cancelling the subscription leaves the process waiting for
/// the client to close it), so waiting would hang the server. The flush is
/// awaited before the exit so the report is never lost.
Future<void> _endAfterWriteFailure(Object error, StackTrace stack) async {
  try {
    stderr.writeln('queued request failed: $error\n$stack');
    await stderr.flush();
  } finally {
    exit(0);
  }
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
