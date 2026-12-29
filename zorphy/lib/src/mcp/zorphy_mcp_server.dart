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
import 'package:path/path.dart' as p;

import '../cli/entity_creator.dart';
import '../cli/models/entity_config.dart';
import '../cli/services/doctor_service.dart';
import '../cli/services/project_validator.dart';
import '../json_to_entity/from_json_pipeline.dart';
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

/// Request ids a `notifications/cancelled` has cancelled. A `tools/call` whose
/// id is in this set is not executed: the notification is honored without
/// needing a scheduler, because the stdio loop already serializes requests and
/// a cancelled id is dropped before its tool body runs. Reset per `main()` so
/// in-process test runs start clean (the real server calls `main` once).
final Set<Object?> _cancelledRequestIds = <Object?>{};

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
  // Fresh cancellation state per server run (the real server runs once; the
  // in-process tests call `main` per case and must not see a previous run's
  // cancelled ids).
  _cancelledRequestIds.clear();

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
      // A malformed byte is replaced, never fatal: its line reaches the
      // parser, which answers -32700, and the server keeps serving.
      .transform(const Utf8Decoder(allowMalformed: true))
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
  final Object? decoded;
  try {
    decoded = jsonDecode(line);
  } on FormatException {
    // A parse error is answered, never dropped: the id is unknowable, so
    // JSON-RPC 2.0 mandates a null one.
    await _writeResponse(jsonEncode(_error(null, -32700, 'Parse error')));
    return;
  }
  if (decoded is! Map<String, Object?>) {
    // A non-object value or a batch array is not a supported request.
    await _writeResponse(jsonEncode(_error(null, -32600, 'Invalid Request')));
    return;
  }
  final Object? id = decoded['id'];
  Map<String, Object?>? response;
  try {
    response = await _handleRequest(decoded);
  } on Object catch (error, stack) {
    // JSON-RPC boundary. The details belong to the server log, never to the
    // JSON-RPC payload:
    // a client sees a stable internal-error message, the operator sees why.
    stderr.writeln('Error: $error\n$stack');
    if (id != null) {
      response = _error(id, -32603, 'Internal error');
    }
  }
  // A notification answers null: it has no response by definition.
  // The -32603 envelope above answers a failed REQUEST. A failed WRITE is not
  // answered with another write: the second write to a broken stdout escapes
  // the sink as an unhandled zone error even though this future carries it
  // too. The queue's error handler reports it and ends the session instead.
  if (response != null) {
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
    // A broken stdout is a failed session, not a clean shutdown: exit
    // non-zero so the client/operator sees the failure in the exit status.
    exit(1);
  }
}

Future<Map<String, Object?>?> _handleRequest(
  Map<String, Object?> request,
) async {
  if (request['jsonrpc'] != '2.0') {
    return _error(null, -32600, 'Invalid Request: jsonrpc must be "2.0"');
  }
  final Object? id = request['id'];
  // JSON-RPC 2.0 allows a string, a number or null as the id. Any other type
  // is an invalid request, answered with a null id because the request's own
  // id cannot be echoed. A notification (no `id` member) and an explicit
  // `"id": null` are both preserved.
  if (id != null && id is! String && id is! num) {
    return _error(
      null,
      -32600,
      'Invalid Request: id must be a string, number or null',
    );
  }
  final Object? method = request['method'];
  if (method is! String || method.isEmpty) {
    return _error(id, -32600, 'Invalid Request: method must be a string');
  }
  // A notification (a request without an `id` member) is work with no
  // answer: run it, drop whatever it produced, and never write a response.
  if (!request.containsKey('id')) {
    try {
      await _dispatch(method, id, request);
    } on Object catch (error, stack) {
      stderr.writeln('notification failed: $error\n$stack');
    }
    return null;
  }
  return _dispatch(method, id, request);
}

Future<Map<String, Object?>> _dispatch(
  String method,
  Object? id,
  Map<String, Object?> request,
) async {
  // JSON-RPC 2.0 requires structured params when the member is present: an
  // object or an array. A scalar or an explicit null is invalid for EVERY
  // method, so it is rejected here instead of only on the tools/call path.
  // The membership test (not a null check) keeps an OMITTED member valid
  // while rejecting a present null one, and each method still validates the
  // structure it accepts.
  final Object? params = request['params'];
  if (request.containsKey('params') && params is! Map && params is! List) {
    return _error(id, -32602, 'Invalid params: expected an object or array');
  }
  switch (method) {
    case 'ping':
      // MCP ping: an empty result, not a tool call and not an error.
      return _success(id, <String, dynamic>{});
    case 'notifications/cancelled':
      // A notification: no response. Record the cancelled request id so a
      // queued tools/call with that id is dropped before it runs.
      final Object? cancelledParams = request['params'];
      final Object? cancelledId = cancelledParams is Map
          ? cancelledParams['requestId']
          : null;
      if (cancelledId != null) _cancelledRequestIds.add(cancelledId);
      return <String, dynamic>{};
    case 'initialize':
      return _success(id, {
        'protocolVersion': '2024-11-05',
        'serverInfo': {'name': 'zorphy', 'version': _version},
        'capabilities': {'tools': <String, dynamic>{}},
      });
    case 'notifications/initialized':
      // The method is a notification by name, but an id-bearing request for
      // it is a REQUEST and must answer a JSON-RPC response envelope, not a
      // bare `{}`. A real notification (no id) drops this result.
      return _success(id, <String, dynamic>{});
    case 'tools/list':
      return _success(id, {'tools': getTools()});
    case 'tools/call':
      final Object? params = request['params'];
      if (params is! Map<String, Object?>) {
        return _error(id, -32602, 'Invalid params: expected an object');
      }
      final Object? name = params['name'];
      if (name is! String) {
        return _error(id, -32602, 'Invalid params: "name" must be a string');
      }
      final Object? rawArguments = params['arguments'];
      if (rawArguments != null && rawArguments is! Map<String, Object?>) {
        return _error(
          id,
          -32602,
          'Invalid params: "arguments" must be an object',
        );
      }
      final arguments =
          rawArguments as Map<String, Object?>? ?? const <String, Object?>{};
      // Honour a cancellation that arrived before this call: drop it, do not
      // execute the tool.
      if (_cancelledRequestIds.contains(id)) {
        return _success(id, <String, dynamic>{});
      }
      try {
        return _success(id, await _callTool(name, arguments));
      } on _InvalidParams catch (error) {
        return _error(id, -32602, error.message);
      }
    default:
      return _error(id, -32601, 'Method not found: $method');
  }
}
