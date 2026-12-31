/// Logical combinators ([ZorphyAnd], [ZorphyOr], [ZorphyNot], [ZorphyNested],
/// issue #303), the typed ordering [ZorphySort] (issue #845) and the composite
/// principal-key ordering [ZorphyKeySort] (zorphy#997) built on [ZorphyFilter].

part of 'zorphy_query_predicates.dart';

final class ZorphyAnd<T> extends ZorphyFilter<T> {
  final List<ZorphyFilter<T>> filters;

  ZorphyAnd(List<ZorphyFilter<T>> filters)
    : filters = List<ZorphyFilter<T>>.unmodifiable(filters);

  @override
  bool matches(T instance) => filters.every((f) => f.matches(instance));

  @override
  Map<String, Object?> toWire() => {
    'op': 'and',
    'filters': [for (final f in filters) f.toWire()],
  };
}

final class ZorphyOr<T> extends ZorphyFilter<T> {
  final List<ZorphyFilter<T>> filters;

  ZorphyOr(List<ZorphyFilter<T>> filters)
    : filters = List<ZorphyFilter<T>>.unmodifiable(filters);

  @override
  bool matches(T instance) => filters.any((f) => f.matches(instance));

  @override
  Map<String, Object?> toWire() => {
    'op': 'or',
    'filters': [for (final f in filters) f.toWire()],
  };
}

final class ZorphyNot<T> extends ZorphyFilter<T> {
  final ZorphyFilter<T> filter;

  const ZorphyNot(this.filter);

  @override
  bool matches(T instance) => !filter.matches(instance);

  @override
  Map<String, Object?> toWire() => {'op': 'not', 'filter': filter.toWire()};
}

/// Matches [T] through a predicate over the value of [field] (issue #303).
///
/// The v3 port of v2's `Nested<TEntity, TValue>`: when the field's value is
/// an [Iterable] the entity matches if ANY element matches [filter];
/// otherwise the value itself must match. A `null` value never matches.
final class ZorphyNested<T, V> extends ZorphyFilter<T> {
  const ZorphyNested(this.field, this.filter);

  /// The field whose value the inner predicate is evaluated against.
  final ZorphyField<T, V> field;

  /// The predicate over the nested value (or its elements).
  final ZorphyFilter<Object?> filter;

  @override
  bool matches(T instance) {
    final value = field.get(instance);
    if (value == null) return false;
    if (value is Iterable) return value.any(filter.matches);
    return filter.matches(value);
  }

  @override
  Map<String, Object?> toWire() => {
    'op': 'nested',
    'field': field.pointer,
    'filter': filter.toWire(),
  };
}

/// A typed ordering over an entity [T], built from a [ZorphyField].
final class ZorphySort<T> {
  final ZorphyField<T, Object?> field;
  final bool descending;

  /// Where a `null` value sorts: `false` (the default) after every present
  /// value, `true` before them.
  ///
  /// The placement is stated, not implied: it holds in both directions, so
  /// `desc()` does not silently flip it (issue #845).
  final bool nullsFirst;

  const ZorphySort({
    required this.field,
    this.descending = false,
    this.nullsFirst = false,
  });

  /// The JSON-compatible wire form (`{"field": ..., "descending": ...}`), plus
  /// `nullsFirst: true` only when a caller asked for it — the default shape
  /// stays the two keys every existing consumer reads.
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'descending': descending,
    if (nullsFirst) 'nullsFirst': true,
  };

  /// Rebuilds a typed sort from [toWire] output; [resolve] as in
  /// [ZorphyFilter.fromWire].
  static ZorphySort<T> fromWire<T>(
    Map<String, Object?> wire,
    ZorphyField<T, Object?>? Function(String pointer) resolve,
  ) {
    final pointer = wire['field'];
    if (pointer is! String) {
      throw FormatException(
        'Invalid ZorphySort wire (field is required): $wire',
      );
    }
    final field = resolve(pointer);
    if (field == null) {
      throw FormatException(
        'Invalid ZorphySort wire (unknown field pointer): $wire',
      );
    }
    return ZorphySort<T>(
      field: field,
      descending: _wireBoolFlag(wire['descending'], wire, 'descending'),
      nullsFirst: _wireBoolFlag(wire['nullsFirst'], wire, 'nullsFirst'),
    );
  }

  /// Orders [a] against [b] by the field.
  ///
  /// Nulls land where [nullsFirst] says — first or last, in either direction.
  /// Presence is compared by the value's natural order when it has one
  /// ([Comparable]); `bool` orders `false` before `true`, and an `enum` orders
  /// by declaration index — a kind with no ordering would otherwise compare
  /// equal to everything and leave the list unsorted (issue #845).
  ///
  /// The comparison is the shared `_compareSortValues` helper (issue #1586),
  /// the one implementation [ZorphyKeySort] also uses.
  int compare(T a, T b) => _compareSortValues(
    field.get(a),
    field.get(b),
    nullsFirst: nullsFirst,
    descending: descending,
  );

  /// A new list of [items] ordered by this sort.
  List<T> sort(Iterable<T> items) => items.toList()..sort(compare);
}

/// Both operands Comparable: their ordering.
///
/// `null` when no ordering exists — a `null` field value or a non-Comparable
/// operand. Callers treat that as *no match*: a `null` is absence, never a
/// value that compares equal to 0, so `nextRefreshAtMillis.lessOrEqual(now)`
/// cannot select an entity whose millis were never set (issue #845).
int? _cmp(Object? a, Object? b) => compareComparable(a, b);

/// Orders [a] against [b] with the shared sort rules (issue #1586).
///
/// The single implementation behind [ZorphySort.compare] and the per-pair
/// comparison in [ZorphyKeySort.compare] — the two copies this replaces cannot
/// drift. Nulls land where [nullsFirst] says (first or last) and are NOT
/// flipped by [descending] (issue #845, stated in both comparators), while
/// value comparisons are. `bool` orders false before true, an `enum` by
/// declaration index, and a [Comparable] by its natural order; a pair with no
/// ordering (mixed incomparable `Comparable`s — [compareComparable] returns
/// null) is a tie (`0`), and two nulls are equal (`0`).
///
/// Cross-type enum operands (issue #1564) share no declared ordering:
/// unrelated enum types must not fall through to a `.index` comparison that
/// would silently rank one enum's members against another's by ordinal, so
/// they are a tie (`0`), matching the mismatched-`Comparable` contract.
int _compareSortValues(
  Object? a,
  Object? b, {
  required bool nullsFirst,
  required bool descending,
}) {
  if (a == null && b == null) return 0;
  if (a == null) return nullsFirst ? -1 : 1;
  if (b == null) return nullsFirst ? 1 : -1;
  var result = 0;
  if (a is Comparable && b is Comparable) {
    final order = compareComparable(a, b);
    if (order != null) result = order;
  } else if (a is bool && b is bool) {
    result = a == b ? 0 : (a ? 1 : -1);
  } else if (a is Enum && b is Enum) {
    if (a.runtimeType == b.runtimeType) {
      result = a.index.compareTo(b.index);
    }
  }
  return descending ? -result : result;
}}

/// A typed ordering over an entity's COMPOSITE principal key (zorphy#997).
///
/// A composite identity is several [components] in declaration order, so the
/// ordering is lexicographic: the first component that differs decides, and a
/// tie on every component is a tie on the key. The per-component comparison is
/// exactly [ZorphySort]'s (natural order for [Comparable], `false` before
/// `true` for a `bool`, declaration order for an `enum`), and a `null` lands
/// where [nullsFirst] says in EITHER direction.
final class ZorphyKeySort<T> {
  /// The key components, in the identity's declaration order.
  final List<ZorphyField<T, Object?>> components;

  /// Whether the whole ordering is reversed.
  final bool descending;

  /// Where a `null` component sorts: after every present value by default.
  final bool nullsFirst;

  const ZorphyKeySort({
    required this.components,
    this.descending = false,
    this.nullsFirst = false,
  });

  /// Orders [a] against [b] by the components, first difference wins.
  ///
  /// Each component's pair goes through the shared `_compareSortValues` helper
  /// (issue #1586) — the same rules [ZorphySort] uses — and the first
  /// non-zero result decides; a tie on every component is a tie on the key.
  int compare(T a, T b) {
    for (final component in components) {
      final result = _compareSortValues(
        component.get(a),
        component.get(b),
        nullsFirst: nullsFirst,
        descending: descending,
      );
      if (result != 0) return result;
    }
    return 0;
  }

  /// A new list of [items] ordered by this key sort.
  List<T> sort(Iterable<T> items) => items.toList()..sort(compare);
}
