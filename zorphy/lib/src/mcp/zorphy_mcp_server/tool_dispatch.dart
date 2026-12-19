part of '../zorphy_mcp_server.dart';

Future<Map<String, Object?>> _callTool(
  String name,
  Map<String, Object?> arguments,
) async {
  try {
    switch (name) {
      case 'create_entity':
        return _text(await _createEntity(arguments));
      case 'create_enum':
        return _text(await _createEnum(arguments));
      case 'add_field':
        return _text(await _addField(arguments));
      case 'list_entities':
        // MCP 2024-11-05 makes `tools/call.params.arguments` optional; an
        // absent object is an empty one, so `_listEntities` falls back to its
        // default directory.
        return _text(await _listEntities(arguments));
      case 'migrate_v3':
        return _text(await _migrateV3(arguments));
      case 'new_entity':
        return _text(await _newEntity(arguments));
      case 'create_entity_from_json':
        return _text(await _createEntityFromJson(arguments));
      case 'build':
        return _text(await _build(arguments));
      case 'validate':
        return _text(await _validate(arguments));
      case 'doctor':
        return _text(await _doctor(arguments));
      default:
        throw ArgumentError('Unknown tool: $name');
    }
  } on _InvalidParams {
    // Bad arguments belong to the protocol envelope (-32602), not to a tool
    // result: the request never reached the tool.
    rethrow;
  } on Object catch (error) {
    // MCP tool boundary: every tool failure is a text result, never a
    // dropped connection.
    return toolErrorResult(error);
  }
}

/// The MCP result for a tool failure: a text result, never a dropped
/// connection, whose message names the problem rather than the class that
/// carried it.
///
/// Public so a test can assert the failure shape and every declared runtime
/// prefix directly: the dispatch itself raises only `ArgumentError` and
/// `StateError`, so the other alternatives would stay unobservable end to end
/// (`specs/1162-mutation-ratchet-survivors`).
Map<String, dynamic> toolErrorResult(Object error) {
  final message = '$error'.replaceFirst(
    RegExp(
      r'^(Bad state|Exception|StateError|ArgumentError|Invalid argument\(s\)): ',
    ),
    '',
  );
  return {
    'content': [
      {'type': 'text', 'text': 'Error: $message'},
    ],
    'isError': true,
  };
}
