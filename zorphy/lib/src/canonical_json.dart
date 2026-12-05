/// The canonical JSON type allowlist (L0-002), shared by every consumer.
///
/// Both the Layer 0 [ZorphyArchetypeValidator] (`lib/validator.dart`) and the
/// generation-time `HierarchyResolver` (`lib/src/parser/hierarchy_resolver.dart`)
/// must agree on which `@ZorphyIntent` field types have a canonical JSON form —
/// the whole point of Layer 0 is that it matches the generator. Keeping the set
/// and its predicate here, in one place, is what stops the two copies from
/// drifting the moment either side edits.
library;

/// The canonical JSON scalar/container type names an `@ZorphyIntent` field may
/// carry. A deliberately conservative allowlist: anything not provably canonical
/// is rejected at generation rather than trusted.
const canonicalJsonTypeNames = <String>{
  'bool',
  'int',
  'double',
  'num',
  'String',
  'Object',
  'Object?',
  'dynamic',
  'Map',
  'Map<String, Object?>',
  'List',
  'Iterable',
};

/// Whether [type] (source text) names one of the canonical JSON forms an intent
/// field can be hashed as: a core scalar, `Object`/`dynamic`, or a
/// `Map`/`List`/`Iterable` (whose *contents* are checked recursively at
/// runtime).
bool hasCanonicalJsonForm(String type) {
  final trimmed = type.trim();
  final base = trimmed.split('<').first.trim();
  return canonicalJsonTypeNames.contains(base) ||
      canonicalJsonTypeNames.contains(trimmed);
}
