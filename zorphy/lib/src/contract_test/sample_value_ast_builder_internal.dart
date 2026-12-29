part of 'sample_value_ast_builder.dart';

/// Whether [spec] is a cyclic reference the extractor stopped expanding.
bool _isUnexpandedNested(
  ZorphyContractFieldSpec spec,
  Set<String> activeTypes,
) {
  if (spec.typeKind != ContractFieldTypeKind.nestedZorphy) return false;
  final nested = spec.nestedVariant;
  return nested == null || activeTypes.contains(nested.concreteClassName);
}

bool _isObjectLike(String source) {
  final type = _nonNullable(source);
  return type == 'Object' || type == 'dynamic';
}

/// [source] without its trailing nullable marker (`Reason?` → `Reason`).
String _nonNullable(String source) {
  final trimmed = source.trim();
  return trimmed.endsWith('?')
      ? trimmed.substring(0, trimmed.length - 1)
      : trimmed;
}

Reference _referType(String source) {
  final trimmed = source.trim();
  final nullable = trimmed.endsWith('?');
  final symbol = nullable ? trimmed.substring(0, trimmed.length - 1) : trimmed;
  return TypeReference(
    (b) => b
      ..symbol = symbol
      ..isNullable = nullable,
  );
}
