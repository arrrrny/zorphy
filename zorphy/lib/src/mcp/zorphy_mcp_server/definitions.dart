part of '../zorphy_mcp_server.dart';

/// Split a comma-separated field list on depth-0 commas only, so a generic
/// type argument (`Map<String, int>`) stays intact. Mirrors the CLI
/// `_CreateCommand._parseFields` so `V:a:String,b:Int` yields two fields here
/// exactly as it does on the CLI (string-variant asymmetry finding).
@visibleForTesting
List<String> splitFieldList(String input) =>
    splitTopLevel(input)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();

@visibleForTesting
List<FieldDefinition> fieldDefinitions(dynamic rawFields) {
  if (rawFields == null) return const [];
  return (rawFields as List)
      .cast<Map<String, dynamic>>()
      .map((field) => decodeField(field))
      .toList();
}

/// Decode one object-form field (`{"name": ..., "type": ...}`) into a
/// [FieldDefinition], preserving a trailing `?` on the type as `nullable` so
/// object-form and string-form (`Selected:note:String?`) variants produce the
/// same optional parameter. `FieldNormalizer` strips the `?` from [type] but
/// never sets `nullable`, so the flag must be detected here.
///
/// Also preserves what the string form carries and the old decoder dropped:
/// the `!` external marker (`name:!Type` → [FieldDefinition.isExternal]) and
/// the wire/json name (`jsonName`/`wireName` → [FieldDefinition.jsonName]),
/// so an object-form field round-trips everything `FieldDefinition.parse`
/// accepts from a string.
@visibleForTesting
FieldDefinition decodeField(Map<String, dynamic> field) {
  final name = field['name'] as String;
  var rawType = field['type'] as String;
  // The `!` external marker (same as the string form `name:!Type`).
  var isExternal = rawType.startsWith('!');
  if (isExternal) rawType = rawType.substring(1);
  final isNullable = rawType.endsWith('?');
  final type = isNullable ? rawType.substring(0, rawType.length - 1) : rawType;
  // The wire name: either key, mirroring the string form's `json=`.
  final jsonName = (field['jsonName'] ?? field['wireName']) as String?;
  // An explicit external flag, in addition to the `!` marker.
  if (field['isExternal'] == true) isExternal = true;
  return FieldDefinition(
    name: name,
    type: type,
    nullable: isNullable,
    jsonName: jsonName,
    isExternal: isExternal,
  );
}

@visibleForTesting
List<UnionVariantDefinition> variantDefinitions(dynamic rawVariants) {
  if (rawVariants == null) return const [];
  return (rawVariants as List).map((raw) {
    if (raw is String) {
      final separator = raw.indexOf(':');
      if (separator <= 0) {
        throw ArgumentError(
          'Invalid variant "$raw"; expected "Variant:field:type".',
        );
      }
      final fieldSource = raw.substring(separator + 1).trim();
      return UnionVariantDefinition(
        name: raw.substring(0, separator).trim(),
        fields: fieldSource.isEmpty
            ? const []
            : splitFieldList(fieldSource).map(FieldDefinition.parse).toList(),
      );
    }
    final variant = raw as Map<String, dynamic>;
    return UnionVariantDefinition(
      name: variant['name'] as String,
      fields: fieldDefinitions(variant['fields']),
    );
  }).toList();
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
