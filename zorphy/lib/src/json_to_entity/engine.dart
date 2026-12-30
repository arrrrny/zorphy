// Shared JSON-to-entity inference engine (#1457).
//
// One engine backs every JSON-to-entity path — the CLI `from-json`, the library
// `JsonToEntity`, and the MCP `create_entity_from_json` (sample mode) — so they
// infer identical fields from identical JSON. Fixes over the previous divergent
// implementations: typed `List<T>` (not `List<dynamic>`), an ISO-8601 gate
// before `DateTime.tryParse`, `null` -> `Object?`, camelCase + keyword-escaped
// Dart field names with the original JSON key carried as a wire name, a honored
// `prefixNested`, and a typed error for a non-object root.
library;

import 'package:meta/meta.dart';

import '../utils/naming_utils.dart';

/// Thrown when the JSON root is not an object. Callers map it to a clean error
/// instead of an uncaught cast/`TypeError`.
class NonObjectJsonException implements Exception {
  const NonObjectJsonException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One inferred field. [dartName] is a valid Dart identifier (camelCased and
/// keyword-escaped); [jsonName] is the original JSON key when it differs from
/// [dartName] (emitted as `@ZorphyField(wireName:)`); [type] is a Dart type
/// string with `$`-prefixed entity references and `List<...>` generics;
/// [nullable] is the nullability.
class JsonFieldSchema {
  const JsonFieldSchema(
    this.dartName,
    this.type,
    this.nullable, {
    this.jsonName,
  });

  final String dartName;
  final String? jsonName;
  final String type;
  final bool nullable;
}

/// One inferred entity (root or nested). [nested] holds the direct child
/// entities; entity names are cumulative when [prefixNested] was on.
class JsonEntitySchema {
  const JsonEntitySchema(this.name, this.fields, this.nested);

  final String name;
  final List<JsonFieldSchema> fields;
  final List<JsonEntitySchema> nested;
}

/// ISO-8601 date / date-time (fractional seconds and numeric offset allowed).
/// Gated BEFORE `DateTime.tryParse`, so a bare 8-digit string such as
/// `20240101` stays a String rather than being read as a date.
final RegExp _iso8601 = RegExp(
  r'^\d{4}-\d{2}-\d{2}'
  r'(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?$',
);



/// The Dart reserved words — a member named after any of these would not
/// compile. Shared by the JSON-to-entity engine and the entity creator so
/// both escape field names identically (issue #1586).
@internal
const Set<String> dartKeywords = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'base',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'covariant',
  'default',
  'deferred',
  'do',
  'dynamic',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'final',
  'finally',
  'for',
  'function',
  'get',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'late',
  'library',
  'mixin',
  'new',
  'null',
  'of',
  'on',
  'operator',
  'part',
  'required',
  'rethrow',
  'return',
  'sealed',
  'set',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'typedef',
  'var',
  'void',
  'when',
  'while',
  'with',
  'yield',
};
/// Converts a JSON key to a valid Dart field identifier: camelCase, keyword
/// escaped with a trailing `_`, and underscore-prefixed when it would not
/// otherwise start as an identifier (e.g. a leading digit).
String dartFieldName(String baseKey) {
  var name = NamingUtils.toCamelCase(baseKey);
  if (name.isEmpty) name = 'field';
  if (dartKeywords.contains(name)) name = '${name}_';
  if (!RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]*$').hasMatch(name)) name = '_$name';
  return name;
}

/// The wire key for [dartName]: the original JSON key (minus a nullable `?`
/// marker) when it differs, else null (the field name is the wire key).
String? wireNameFor(String baseKey, String dartName) =>
    baseKey == dartName ? null : baseKey;

/// Infers the entity schema for [json] (a JSON object) named [name]. Throws
/// [NonObjectJsonException] when the root is not an object.
JsonEntitySchema parseJsonSchema(
  dynamic json,
  String name, {
  bool prefixNested = true,
}) {
  if (json is! Map<String, dynamic>) {
    throw NonObjectJsonException(
      'Expected a JSON object at the top level, '
      'got ${json == null ? 'null' : json.runtimeType}',
    );
  }
  return _parseObject(json, name, prefixNested, null);
}

JsonEntitySchema _parseObject(
  Map<String, dynamic> json,
  String name,
  bool prefixNested,
  String? parentPrefix,
) {
  final fullName = (prefixNested && parentPrefix != null)
      ? '$parentPrefix$name'
      : name;
  final fields = <JsonFieldSchema>[];
  final nested = <JsonEntitySchema>[];

  for (final entry in json.entries) {
    final key = entry.key;
    // A trailing `?` marks the field nullable (the existing from-json
    // convention) and is not part of the wire key.
    final nullableMarker = key.endsWith('?');
    final baseKey = nullableMarker ? key.substring(0, key.length - 1) : key;
    final dartName = dartFieldName(baseKey);
    final jsonName = wireNameFor(baseKey, dartName);
    final value = entry.value;
    final isNullable = nullableMarker || value == null;

    if (value is Map<String, dynamic>) {
      final child = _parseObject(
        value,
        NamingUtils.toPascalCase(baseKey),
        prefixNested,
        prefixNested ? fullName : null,
      );
      fields.add(
        JsonFieldSchema(
          dartName,
          '\$${child.name}',
          isNullable,
          jsonName: jsonName,
        ),
      );
      nested.add(child);
    } else if (value is List &&
        value.isNotEmpty &&
        value.first is Map<String, dynamic>) {
      // A list of objects is a list of the singularized nested entity.
      final child = _parseObject(
        value.first as Map<String, dynamic>,
        NamingUtils.toPascalCase(NamingUtils.singularize(baseKey)),
        prefixNested,
        prefixNested ? fullName : null,
      );
      fields.add(
        JsonFieldSchema(
          dartName,
          'List<\$${child.name}>',
          isNullable,
          jsonName: jsonName,
        ),
      );
      nested.add(child);
    } else {
      fields.add(
        JsonFieldSchema(
          dartName,
          _inferPrimitiveType(value),
          isNullable,
          jsonName: jsonName,
        ),
      );
    }
  }

  return JsonEntitySchema(fullName, fields, nested);
}

String _inferPrimitiveType(dynamic value) {
  if (value == null) return 'Object';
  if (value is String) {
    // The ISO-8601 gate runs before DateTime.tryParse.
    return _iso8601.hasMatch(value) && DateTime.tryParse(value) != null
        ? 'DateTime'
        : 'String';
  }
  if (value is int) return 'int';
  if (value is double) return 'double';
  if (value is bool) return 'bool';
  if (value is List) {
    if (value.isEmpty) return 'List<dynamic>';
    return 'List<${_inferPrimitiveType(value.first)}>';
  }
  return 'Object';
}
