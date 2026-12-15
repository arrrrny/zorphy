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
@visibleForTesting
FieldDefinition decodeField(Map<String, dynamic> field) {
  final name = field['name'] as String;
  final rawType = field['type'] as String;
  final isNullable = rawType.endsWith('?');
  final type = isNullable ? rawType.substring(0, rawType.length - 1) : rawType;
  return FieldDefinition(name: name, type: type, nullable: isNullable);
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
