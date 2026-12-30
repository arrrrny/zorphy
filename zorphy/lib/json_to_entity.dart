/// JSON to Zorphy entity converter
/// Infers types from JSON and generates Zorphy entities
///
/// Thin facade over the shared engine (`lib/src/json_to_entity/engine.dart`)
/// so the CLI, the MCP, and this library infer identically (#1457).
library;

import 'src/json_to_entity/engine.dart';

class JsonToEntity {
  final bool prefixNested;

  /// Creates a converter that can prefix nested entity names.
  JsonToEntity({this.prefixNested = true});

  /// Parses JSON into an entity definition tree.
  JsonEntityResult parse(
    Map<String, dynamic> json,
    String name, {
    String? parentPrefix,
  }) {
    // Preserve the legacy accumulation: a non-null parentPrefix prefixes the
    // root name when prefixing is on (mirrors the previous recursion).
    final rootName = (prefixNested && parentPrefix != null)
        ? '$parentPrefix$name'
        : name;
    return _toResult(
      parseJsonSchema(json, rootName, prefixNested: prefixNested),
    );
  }

  JsonEntityResult _toResult(JsonEntitySchema schema) => JsonEntityResult(
    schema.name,
    [for (final f in schema.fields) Field(f.dartName, f.type, f.nullable)],
    [for (final child in schema.nested) _toResult(child)],
  );
}

class JsonEntityResult {
  final String name;
  final List<Field> fields;
  final List<JsonEntityResult> nested;

  /// Creates a parsed entity result with fields and nested entities.
  JsonEntityResult(this.name, this.fields, this.nested);
}

class Field {
  final String name;
  final String type;
  final bool nullable;

  /// Creates a field descriptor with type and nullability.
  Field(this.name, this.type, this.nullable);

  /// Returns the type string with nullability applied.
  String get fullType => nullable && !type.endsWith('?') ? '$type?' : type;
}
