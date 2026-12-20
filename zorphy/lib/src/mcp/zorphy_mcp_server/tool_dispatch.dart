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

/// An invalid tool argument: answered as JSON-RPC `-32602` (Invalid params),
/// because the request never reached the tool's own error surface.
class _InvalidParams implements Exception {
  const _InvalidParams(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads a required non-empty string argument.
String _requireString(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value is String && value.isNotEmpty) return value;
  throw _InvalidParams('Invalid params: "$name" must be a non-empty string');
}

/// Reads an optional string argument (`null` when absent).
String? _optionalString(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value == null) return null;
  if (value is String) return value;
  throw _InvalidParams('Invalid params: "$name" must be a string');
}

/// Reads an optional boolean argument (`null` when absent).
bool? _optionalBool(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value == null) return null;
  if (value is bool) return value;
  throw _InvalidParams('Invalid params: "$name" must be a boolean');
}

/// Reads an optional array argument (`null` when absent).
List<Object?>? _optionalList(Map<String, Object?> arguments, String name) {
  final Object? value = arguments[name];
  if (value == null) return null;
  if (value is List) return value;
  throw _InvalidParams('Invalid params: "$name" must be an array');
}

/// Reads a required array-of-strings argument.
List<String> _requireStrings(Map<String, Object?> arguments, String name) {
  final List<Object?>? values = _optionalList(arguments, name);
  if (values == null) {
    throw _InvalidParams('Invalid params: "$name" is required');
  }
  final result = <String>[];
  for (final value in values) {
    if (value is! String) {
      throw _InvalidParams(
        'Invalid params: "$name" must be an array of strings',
      );
    }
    result.add(value);
  }
  return result;
}

/// Validates the members [decodeField] casts blindly, so a malformed object
/// field is `-32602` (invalid params) instead of a raw cast error surfaced as
/// a tool-result failure.
void _validateFieldMembers(
  Map<String, Object?> field, {
  required String argument,
}) {
  if (field['name'] is! String) {
    throw _InvalidParams(
      'Invalid params: "$argument" entries need a string "name"',
    );
  }
  if (field['type'] is! String) {
    throw _InvalidParams(
      'Invalid params: "$argument" entries need a string "type"',
    );
  }
}

/// Decodes an optional array-of-objects `fields` argument (validated here so
/// the decoder never sees a shape it would cast blindly).
List<FieldDefinition> _fieldDefinitions(
  Map<String, Object?> arguments,
  String name, {
  bool required = false,
}) {
  final List<Object?>? raw = _optionalList(arguments, name);
  if (raw == null) {
    if (required) throw _InvalidParams('Invalid params: "$name" is required');
    return const [];
  }
  for (final field in raw) {
    if (field is! Map<String, Object?>) {
      throw _InvalidParams(
        'Invalid params: "$name" must be an array of objects',
      );
    }
    _validateFieldMembers(field, argument: name);
  }
  return fieldDefinitions(raw);
}

/// Decodes an optional `variants` argument: strings or objects, nothing else.
///
/// Object variants are validated recursively before the decoder casts their
/// `name` and hands `fields` back to [fieldDefinitions].
List<UnionVariantDefinition> _variantDefinitions(
  Map<String, Object?> arguments,
) {
  final List<Object?>? raw = _optionalList(arguments, 'variants');
  if (raw == null) return const [];
  for (final variant in raw) {
    if (variant is String) continue;
    if (variant is! Map<String, Object?>) {
      throw _InvalidParams(
        'Invalid params: "variants" must be an array of strings or objects',
      );
    }
    if (variant['name'] is! String) {
      throw _InvalidParams(
        'Invalid params: "variants" entries need a string "name"',
      );
    }
    final Object? fields = variant['fields'];
    if (fields == null) continue;
    if (fields is! List) {
      throw _InvalidParams(
        'Invalid params: "variants" "fields" must be an array',
      );
    }
    for (final field in fields) {
      if (field is! Map<String, Object?>) {
        throw _InvalidParams(
          'Invalid params: "variants" "fields" must be an array of objects',
        );
      }
      _validateFieldMembers(field, argument: 'variants[].fields');
    }
  }
  return variantDefinitions(raw);
}
