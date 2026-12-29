// The comparison/collection/string builder extensions and ZorphyIndex of zorphy_field.dart.\///
///
// Part of zorphy_field.dart; see the facade for ZorphyField itself.
part of '../zorphy_field.dart';

/// An `int` field named `…Millis` (`lastRefreshedAtMillis`) is a **temporal
/// millis** value — an epoch-millisecond instant, not a plain number. It takes
/// this family unchanged (`nextRefreshAtMillis.lessOrEqual(now).matches(…)`
/// and `inRange(from, to)` compare the instant numerically); the name is the
/// contract, so a query reads as a time comparison (issue #845).
extension ZorphyComparableFieldX<T, V extends Comparable<Object>>
    on ZorphyField<T, V> {
  /// Matches when the field orders before [value].
  ZorphyFilter<T> lessThan(V value) => ZorphyLessThan<T, V>(this, value);

  /// Matches when the field orders before or at [value].
  ZorphyFilter<T> lessThanOrEqual(V value) =>
      ZorphyLessThanOrEqual<T, V>(this, value);

  /// Matches when the field orders after [value].
  ZorphyFilter<T> greaterThan(V value) => ZorphyGreaterThan<T, V>(this, value);

  /// Matches when the field orders after or at [value].
  ZorphyFilter<T> greaterThanOrEqual(V value) =>
      ZorphyGreaterThanOrEqual<T, V>(this, value);

  /// The issue-named spelling of [lessThanOrEqual]: `lessOrEqual` (issue #845).
  ZorphyFilter<T> lessOrEqual(V value) => lessThanOrEqual(value);

  /// The issue-named spelling of [greaterThanOrEqual]: `greaterOrEqual`
  /// (issue #845).
  ZorphyFilter<T> greaterOrEqual(V value) => greaterThanOrEqual(value);

  /// Matches when the field lies within [lo]..[hi], **both bounds inclusive**
  /// (issue #845: "offers priced below Y" over a `double`).
  ZorphyFilter<T> inRange(V lo, V hi) =>
      greaterThanOrEqual(lo).and(lessThanOrEqual(hi));
}

/// The same ordering family over a **nullable** scalar — `int?`, `String?`,
/// `double?` (issue #845).
///
/// The non-nullable [ZorphyComparableFieldX] cannot serve these: `int?` is not
/// a `Comparable<Object>`, so `rank.lessThan(3)` had no operator at all and a
/// nullable range could only be hand-written. A `null` value never satisfies
/// any predicate built here — absence is [ZorphyField.isNull]'s business, and
/// an unset `nextRefreshAtMillis` is **not** "due now".
extension ZorphyNullableComparableFieldX<T, V extends Comparable<Object>>
    on ZorphyField<T, V?> {
  /// Matches when the field is present and orders before [value].
  ZorphyFilter<T> lessThan(V value) => ZorphyLessThan<T, V?>(this, value);

  /// Matches when the field is present and orders before or at [value].
  ZorphyFilter<T> lessThanOrEqual(V value) =>
      ZorphyLessThanOrEqual<T, V?>(this, value);

  /// Matches when the field is present and orders after [value].
  ZorphyFilter<T> greaterThan(V value) => ZorphyGreaterThan<T, V?>(this, value);

  /// Matches when the field is present and orders after or at [value].
  ZorphyFilter<T> greaterThanOrEqual(V value) =>
      ZorphyGreaterThanOrEqual<T, V?>(this, value);

  /// The issue-named spelling of [lessThanOrEqual] (issue #845).
  ZorphyFilter<T> lessOrEqual(V value) => lessThanOrEqual(value);

  /// The issue-named spelling of [greaterThanOrEqual] (issue #845).
  ZorphyFilter<T> greaterOrEqual(V value) => greaterThanOrEqual(value);

  /// Matches when the field is present and lies within [lo]..[hi], both
  /// bounds inclusive (issue #845: `nextRefreshAtMillis <= now` with a
  /// nullable millis field).
  ZorphyFilter<T> inRange(V lo, V hi) =>
      greaterThanOrEqual(lo).and(lessThanOrEqual(hi));
}

/// The `bool` family: `bool` has no ordering, so equality is spelled
/// [only] — `active.only(true)` / `active.only(false)` (issue #845).
extension ZorphyBoolFieldX<T> on ZorphyField<T, bool> {
  /// Matches when the field is exactly [value].
  ZorphyFilter<T> only(bool value) => ZorphyEquals<T, bool>(this, value);
}

/// Substring predicates for `String` fields.
extension ZorphyStringFieldX<T> on ZorphyField<T, String> {
  /// Matches when the field contains [substring].
  ZorphyFilter<T> contains(String substring, {bool caseSensitive = true}) =>
      ZorphyContains<T>(this, substring, caseSensitive: caseSensitive);

  /// Matches when the field starts with [prefix].
  ZorphyFilter<T> startsWith(String prefix) =>
      ZorphyStartsWith<T>(this, prefix);
}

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

  /// Declares an index: `@ZorphyIndex(#price)` or
  /// `@ZorphyIndex([#sellerId, #sku], unique: true)`.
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
