/// Field-shape predicates shared by the spec builders.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// Whether [field]'s declared type is one of [node]'s own type parameters
/// (`P data`, `T value`), optionally nullable.
///
/// A type parameter is opaque to the emitter, so such a field MAY hold a
/// `List`/`Set`/`Map` at runtime — and a snapshotted or caller-built
/// collection is a different instance on every value. Comparing it with
/// `==` then compares identities and `value == value.copyWith()` fails for
/// a `Map` payload (#294) — the same defect #285 fixed for DECLARED
/// collections, resurfacing through a generic. Those fields route through
/// the shared `zorphyCollectionEquals` runtime helper, which falls back to
/// for a non-collection.
bool _isTypeParameterField(ZorphyNodeIr node, PolymorphicField field) {
  var bare = _lowerType(field.emittedType).trim();
  if (bare.endsWith('?')) bare = bare.substring(0, bare.length - 1).trim();
  if (bare.isEmpty) return false;
  return node.typeParameters.any((parameter) {
    final name = parameter
        .split(RegExp(r'\s+(extends|super|in)\b'))
        .first
        .trim();
    return name == bare;
  });
}

/// Whether [field]'s `==`/`hashCode` must go through the dynamic collection
/// helpers: a declared collection, or a type-parameter-typed field.
bool _comparesByContent(ZorphyNodeIr node, PolymorphicField field) =>
    _collectionType(field.emittedType) != null ||
    _isTypeParameterField(node, field);

/// The bare collection type of [emittedType] (`List<String>`,
/// `Map<String, int>`), outer nullable suffix removed, or `null` when the
/// type is not a `List`/`Set`/`Map`.
///
/// The element/value arguments are kept verbatim (`Map<String, int>`), so a
/// snapshot built on this type copies against the declared field. Two
/// normalizations matter:
/// * `$`-prefixed generator declarations are lowered, exactly like the
///   storage field, `copyWith` and the `fromTrusted` parameter — otherwise
///   `List<$Address>` names a type that does not exist (#285 review).
/// * only the OUTER nullable suffix is removed. Inner `?` markers belong to
///   the element type (`List<String?>`, `Map<String, int?>`) and must survive,
///   or the copy cannot accept its own declared parameter (#285 review).
String? _collectionType(String emittedType) {
  var bare = _lowerType(emittedType).trim();
  if (bare.endsWith('?')) {
    bare = bare.substring(0, bare.length - 1).trim();
  }
  if (bare.startsWith('List<') && bare.endsWith('>')) return bare;
  if (bare.startsWith('Set<') && bare.endsWith('>')) return bare;
  if (bare.startsWith('Map<') && bare.endsWith('>')) return bare;
  return null;
}

/// The snapshot expression for a collection field of [emittedType]
/// (`List<String>.unmodifiable`, `Map<String, int>.unmodifiable`, …): the
/// constructor [_collectionType] names, or `null` when the type is not a
/// `List`/`Set`/`Map`.
///
/// EVERY archetype snapshots into an UNMODIFIABLE copy (issue #1137, aligning
/// #1040's value policy): `Map.of` copies but stays mutable, which let
/// `value.headers['x'] = 'y'` mutate an already-built instance — the same
/// defect for an entity or a state as for a value, since all three are
/// generated immutable data holders whose collections are replaced through
/// `copyWith`/patch, never mutated in place.
String? _collectionSnapshot(String emittedType) {
  final bare = _collectionType(emittedType);
  if (bare == null) return null;
  return '$bare.unmodifiable';
}

// ── Union root: variant factories & user members (#271) ───────────
