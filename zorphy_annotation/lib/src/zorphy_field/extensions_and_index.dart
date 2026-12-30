// The index and field-list helpers of zorphy_field.dart.
//
// Part of zorphy_field.dart; see the facade for ZorphyField itself.
// The predicate builder extensions (comparable/nullable/bool/string and the
// ZorphyField builder methods) moved to zorphy_query_predicates.dart so that
// library need not import this one (issue #1578 — the 2-file import cycle).
part of '../zorphy_field.dart';

/// Wire resolution over a generated `<Entity>Fields.all` list.
extension ZorphyFieldListX<T> on List<ZorphyField<T, Object?>> {
  /// The field addressed by [pointer], or `null`.
  ZorphyField<T, Object?>? byPointer(String pointer) {
    for (final field in this) {
      if (field.pointer == pointer) return field;
    }
    return null;
  }
}

/// One index over an entity [T].
///
/// Also the repeatable class annotation that DECLARES an index: the positional
/// argument is a `Symbol` (`#price`) or an ordered `List<Symbol>`
/// (`[#sellerId, #sku]`), and [unique] defaults to `false`. A declared name
/// overrides the default (the joined component names).
///
/// The explicit `Object?` bound is what keeps `@ZorphyIndex([...])` free of
/// `inference_failure_on_instance_creation` under `strict-inference`: the
/// annotation passes no type argument, and a declared bound is the fallback
/// where an unconstrained parameter would fall back to `dynamic` (issue #1210).
final class ZorphyIndex<T extends Object?> {
  /// The runtime index name.
  ///
  /// In the annotation form this is the DECLARED name, or `''` when the
  /// annotation sets none (the generator then derives the joined component
  /// names). In the runtime form it is always non-empty.
  final String name;

  /// The ordered component fields of the index, in declaration order.
  ///
  /// Empty in the annotation form, where the components are declared symbols
  /// ([componentSymbols]) resolved against the entity at generation time.
  final List<ZorphyField<T, Object?>> fields;

  /// Whether the index enforces tuple uniqueness.
  final bool unique;

  /// The annotation form's raw declared value: a `Symbol` or `List<Symbol>`.
  ///
  /// `null` in the runtime form.
  final Object? declared;

  /// Declares an index: `@ZorphyIndex(#price)` or `@ZorphyIndex([#sellerId, #sku], unique: true)`.
  const ZorphyIndex(Object? components, {String? name, this.unique = false})
    : nestedPaths = null,
      declared = components,
      name = name ?? '',
      fields = const [];

  /// The runtime form emitted by `<Entity>Indexes`.
  const ZorphyIndex.define({
    required this.name,
    required this.fields,
    this.unique = false,
  }) : nestedPaths = null,
       declared = null;

  /// The nested component paths declared via [ZorphyIndex.path], or `null`
  /// for the symbol and runtime forms (issue #1275).
  ///
  /// Each entry is a dot-separated getter chain on the entity, e.g.
  /// `'current.observedAtMillis'`.
  ///
  /// Named `nestedPaths`, not `paths`: a downstream package extends
  /// `ZorphyIndex` with an extension member named `paths`, and an instance
  /// member shadows an extension member of the same name, which broke the
  /// published `zuraffa_core` compile (the downstream-compat release gate).
  final List<String>? nestedPaths;

  /// Declares an index over nested `@ZorphyValue` getter paths:
  /// `@ZorphyIndex.path(['current.observedAtMillis'])` (issue #1275).
  ///
  /// Each path is validated against the entity's nested getters at generation
  /// time and emits a `ZorphyField` whose pointer is the RFC 6901 chain
  /// (`/current/observedAtMillis`), so a store can range-query it without
  /// hoisting the leaf onto the entity.
  const ZorphyIndex.path(
    List<String> paths, {
    String? name,
    this.unique = false,
  }) : nestedPaths = paths,
       declared = paths,
       name = name ?? '',
       fields = const [];

  /// The declared component symbols, normalized to an ordered list.
  ///
  /// `#id` is `[#id]` and `[#sellerId, #sku]` is itself; anything else is
  /// rejected rather than silently ignored, mirroring
  /// `ZorphyEntity.principalKeyComponents`. A [ZorphyIndex.path] annotation
  /// carries [nestedPaths] instead and has no symbols.
  List<Symbol> get componentSymbols {
    // The path form declares strings in [nestedPaths], not symbols: answer the
    // empty list its documentation promises instead of falling through to
    // the ArgumentError below.
    if (nestedPaths != null) return const <Symbol>[];
    final value = declared;
    if (value == null) return const <Symbol>[];
    if (value is Symbol) return <Symbol>[value];
    if (value is List<Symbol>) return List<Symbol>.unmodifiable(value);
    throw ArgumentError.value(
      value,
      'components',
      'must be a Symbol (#price) or an ordered List<Symbol> '
          '([#sellerId, #sku])',
    );
  }

  @override
  String toString() => fields.isEmpty
      ? 'ZorphyIndex(declared: $declared, unique: $unique)'
      : 'ZorphyIndex($name: ${[for (final field in fields) field.name]}, '
            'unique: $unique)';
}
