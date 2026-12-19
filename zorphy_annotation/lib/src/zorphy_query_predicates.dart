/// Typed query predicates over the generated `<Entity>Fields` descriptors
/// (issue #247).
///
/// A [ZorphyField] builds [ZorphyFilter] and [ZorphySort] values through its
/// `equals` / `lessThan` / `asc` / ... methods; a filter combines through
/// `and` / `or` / `not`, evaluates in memory through [ZorphyFilter.matches],
/// and travels to a remote datasource through [ZorphyFilter.toWire] — a
/// JSON-compatible map keyed by the field's JSON Pointer, so `zuraffa`
/// remote datasources and `zuraffa_ui` `store-query:` URIs serialize typed
/// predicates cleanly. [ZorphyFilter.fromWire] / [ZorphySort.fromWire]
/// reconstruct the typed predicate from that map, given a resolver that maps
/// a pointer back to its field (the generated `all` list provides one via
/// [byPointer]).
///
/// These live BESIDE the v2-era `Field` / `Filter` / `Sort` in
/// `src/query/` — the v2 types are unexported legacy surface kept for the
/// migrator; nothing in this library references them.
library;

import 'archetype_bases.dart';
import 'zorphy_field.dart';

/// A typed predicate over an entity [T], built from its [ZorphyField]s.
sealed class ZorphyFilter<T> {
  const ZorphyFilter();

  /// Evaluates this predicate against [instance].
  bool matches(T instance);

  /// The JSON-compatible wire form (`{"field": ..., "op": ..., "value": ...}`).
  Map<String, Object?> toWire();

  /// Rebuilds a typed predicate from [toWire] output.
  ///
  /// [resolve] maps a field pointer (e.g. `/price`) back to its
  /// [ZorphyField]; the generated `<Entity>Fields.all` list resolves one via
  /// [byPointer]. Unknown pointers and unknown ops throw
  /// [FormatException] — a silently-mismatched remote predicate is worse
  /// than a loud one.
  ///
  /// A nested predicate (`op: 'nested'`, issue #303) carries a filter over the
  /// nested TYPE, which this resolver cannot see: [resolveNested] decodes it.
  /// Without a [resolveNested], a nested wire is a loud [FormatException] —
  /// never a predicate that silently matches nothing.
  /// [maxDepth] bounds the recursion this decoder performs: the root wire is
  /// depth 0, each `and` / `or` element, `not` operand and `nested` filter is
  /// one level deeper, and a wire deeper than [maxDepth] throws
  /// [FormatException] instead of overflowing the stack on a cyclic payload.
  /// It defaults to [zorphyWireMaxDepth], the same shared bound the generated
  /// archetype encoders apply. The budget also crosses a `nested` boundary:
  /// the wire handed to [resolveNested] is validated against the remaining
  /// depth and rejected when it is deeper than that or cyclic, so a
  /// self-referential nested wire fails loudly instead of recursing forever.
  /// [resolveNested] still applies its own bound when it decodes the nested
  /// type.
  static ZorphyFilter<T> fromWire<T>(
    Map<String, Object?> wire,
    ZorphyField<T, Object?>? Function(String pointer) resolve, {
    ZorphyFilter<Object?> Function(Map<String, Object?> wire)? resolveNested,
    int maxDepth = zorphyWireMaxDepth,
  }) {
    if (maxDepth < 0) {
      throw ArgumentError.value(maxDepth, 'maxDepth', 'must not be negative');
    }
    return _fromWire<T>(
      wire,
      resolve,
      resolveNested,
      depth: 0,
      maxDepth: maxDepth,
    );
  }

  static ZorphyFilter<T> _fromWire<T>(
    Map<String, Object?> wire,
    ZorphyField<T, Object?>? Function(String pointer) resolve,
    ZorphyFilter<Object?> Function(Map<String, Object?> wire)? resolveNested, {
    required int depth,
    required int maxDepth,
  }) {
    _checkDepth(wire, depth, maxDepth);
    final op = _stringOrNull(wire['op'], wire, 'op');
    final pointer = _stringOrNull(wire['field'], wire, 'field');
    switch (op) {
      case 'nested':
        final raw = wire['filter'];
        if (resolveNested == null) {
          throw _badWire(wire, 'a nested filter needs a resolveNested');
        }
        if (pointer == null) throw _badWire(wire, 'field is required');
        final outer = resolve(pointer);
        if (outer == null) throw _badWire(wire, 'unknown field pointer');
        _checkDepth(wire, depth + 1, maxDepth);
        final inner = _expectStringKeyedMap(raw, wire, 'filter');
        _checkNestedWire(inner, maxDepth - depth - 1);
        return ZorphyNested<T, Object?>(outer, resolveNested(inner));
      case 'and':
      case 'or':
        final raw = wire['filters'];
        if (raw is! List) throw _badWire(wire, 'filters must be a list');
        final filters = <ZorphyFilter<T>>[
          for (var i = 0; i < raw.length; i++)
            _fromWire<T>(
              _expectStringKeyedMap(raw[i], wire, 'filters[$i]'),
              resolve,
              resolveNested,
              depth: depth + 1,
              maxDepth: maxDepth,
            ),
        ];
        return op == 'and' ? ZorphyAnd<T>(filters) : ZorphyOr<T>(filters);
      case 'not':
        final inner = wire['filter'];
        return ZorphyNot<T>(
          _fromWire<T>(
            _expectStringKeyedMap(inner, wire, 'filter'),
            resolve,
            resolveNested,
            depth: depth + 1,
            maxDepth: maxDepth,
          ),
        );
    }
    if (pointer == null) throw _badWire(wire, 'field is required');
    final field = resolve(pointer);
    if (field == null) throw _badWire(wire, 'unknown field pointer');
    final value = wire['value'];
    final caseSensitive = wire['caseSensitive'];
    return switch (op) {
      'eq' => ZorphyEquals<T, Object?>(field, value),
      'neq' => ZorphyNotEquals<T, Object?>(field, value),
      'in' => ZorphyIn<T, Object?>(
        field,
        value is List
            ? List<Object?>.unmodifiable(value)
            : throw _badWire(wire, 'value must be a list'),
      ),
      'isNull' => ZorphyIsNull<T>(field),
      'isNotNull' => ZorphyIsNotNull<T>(field),
      'lt' => ZorphyLessThan<T, Object?>(field, value),
      'lte' => ZorphyLessThanOrEqual<T, Object?>(field, value),
      'gt' => ZorphyGreaterThan<T, Object?>(field, value),
      'gte' => ZorphyGreaterThanOrEqual<T, Object?>(field, value),
      'contains' => ZorphyContains<T>(
        field,
        value is String
            ? value
            : throw _badWire(wire, 'value must be a string'),
        caseSensitive: caseSensitive is! bool || caseSensitive,
      ),
      'startsWith' => ZorphyStartsWith<T>(
        field,
        value is String
            ? value
            : throw _badWire(wire, 'value must be a string'),
      ),
      _ => throw _badWire(wire, 'unknown op'),
    };
  }

  /// Combines this predicate with [other] — both must match.
  ZorphyFilter<T> and(ZorphyFilter<T> other) => ZorphyAnd<T>([this, other]);

  /// Combines this predicate with [other] — either matching is enough.
  ZorphyFilter<T> or(ZorphyFilter<T> other) => ZorphyOr<T>([this, other]);

  /// Negates this predicate.
  ZorphyFilter<T> not() => ZorphyNot<T>(this);

  static FormatException _badWire(Map<String, Object?> wire, String why) =>
      FormatException('Invalid ZorphyFilter wire ($why): $wire');

  /// Rejects a wire nested deeper than [maxDepth] with a [FormatException].
  static void _checkDepth(Map<String, Object?> wire, int depth, int maxDepth) {
    if (depth > maxDepth) {
      throw _badWire(wire, 'nesting depth exceeds maxDepth $maxDepth');
    }
  }

  /// Rejects a nested wire that is deeper than [maxDepth] or cyclic before
  /// [resolveNested] recurses into it. The nested decode restarts at depth 0,
  /// so this walk is what carries the remaining budget across the boundary.
  static void _checkNestedWire(Map<String, Object?> wire, int maxDepth) {
    final pending = <(Map<String, Object?>, int, bool)>[(wire, 0, false)];
    final onPath = <Map<String, Object?>>{};
    while (pending.isNotEmpty) {
      final (node, depth, leaving) = pending.removeLast();
      if (leaving) {
        onPath.remove(node);
        continue;
      }
      if (depth > maxDepth) {
        throw _badWire(
          node,
          'the nested filter exceeds the remaining maxDepth $maxDepth',
        );
      }
      if (!onPath.add(node)) {
        throw _badWire(node, 'the filter wire is cyclic');
      }
      pending.add((node, depth, true));
      for (final child in _wireChildren(node)) {
        pending.add((child, depth + 1, false));
      }
    }
  }

  /// The child wires a filter wire nests: `filter` for `not` / `nested`, and
  /// each element of `filters` for `and` / `or`.
  static Iterable<Map<String, Object?>> _wireChildren(
    Map<String, Object?> wire,
  ) sync* {
    switch (wire['op']) {
      case 'not' || 'nested':
        final child = wire['filter'];
        if (child is Map<String, Object?>) yield child;
      case 'and' || 'or':
        final children = wire['filters'];
        if (children is List) {
          for (final child in children) {
            if (child is Map<String, Object?>) yield child;
          }
        }
    }
  }

  /// Reads [value] as a nullable string, rejecting a non-string wire entry
  /// with a [FormatException] instead of a raw [TypeError].
  static String? _stringOrNull(
    Object? value,
    Map<String, Object?> wire,
    String key,
  ) {
    if (value == null || value is String) return value as String?;
    throw _badWire(wire, '$key must be a string, got ${value.runtimeType}');
  }

  /// Reads [value] as a map keyed by [String], rejecting a non-map entry or a
  /// non-[String] key with a [FormatException] instead of a raw [TypeError].
  static Map<String, Object?> _expectStringKeyedMap(
    Object? value,
    Map<String, Object?> wire,
    String path,
  ) {
    if (value is! Map) throw _badWire(wire, '$path must be a map');
    final result = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) {
        throw _badWire(
          wire,
          '$path must have String keys, got ${key.runtimeType}',
        );
      }
      result[key] = entry.value;
    }
    return result;
  }
}

final class ZorphyEquals<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyEquals(this.field, this.value);

  @override
  bool matches(T instance) => field.get(instance) == value;

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'eq',
    'value': value,
  };
}

final class ZorphyNotEquals<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyNotEquals(this.field, this.value);

  @override
  bool matches(T instance) => field.get(instance) != value;

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'neq',
    'value': value,
  };
}

final class ZorphyIn<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final List<V> values;

  const ZorphyIn(this.field, this.values);

  @override
  bool matches(T instance) => values.contains(field.get(instance));

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'in',
    'value': values,
  };
}

final class ZorphyIsNull<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;

  const ZorphyIsNull(this.field);

  @override
  bool matches(T instance) => field.get(instance) == null;

  @override
  Map<String, Object?> toWire() => {'field': field.pointer, 'op': 'isNull'};
}

final class ZorphyIsNotNull<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;

  const ZorphyIsNotNull(this.field);

  @override
  bool matches(T instance) => field.get(instance) != null;

  @override
  Map<String, Object?> toWire() => {'field': field.pointer, 'op': 'isNotNull'};
}

final class ZorphyLessThan<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyLessThan(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order < 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'lt',
    'value': value,
  };
}

final class ZorphyLessThanOrEqual<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyLessThanOrEqual(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order <= 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'lte',
    'value': value,
  };
}

final class ZorphyGreaterThan<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyGreaterThan(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order > 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'gt',
    'value': value,
  };
}

final class ZorphyGreaterThanOrEqual<T, V> extends ZorphyFilter<T> {
  final ZorphyField<T, V> field;
  final V value;

  const ZorphyGreaterThanOrEqual(this.field, this.value);

  @override
  bool matches(T instance) {
    final order = _cmp(field.get(instance), value);
    return order != null && order >= 0;
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'gte',
    'value': value,
  };
}

final class ZorphyContains<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;
  final String substring;
  final bool caseSensitive;

  const ZorphyContains(this.field, this.substring, {this.caseSensitive = true});

  @override
  bool matches(T instance) {
    final value = field.get(instance);
    if (value is! String) return false;
    if (caseSensitive) return value.contains(substring);
    return value.toLowerCase().contains(substring.toLowerCase());
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'contains',
    'value': substring,
    if (!caseSensitive) 'caseSensitive': false,
  };
}

final class ZorphyStartsWith<T> extends ZorphyFilter<T> {
  final ZorphyField<T, Object?> field;
  final String prefix;

  const ZorphyStartsWith(this.field, this.prefix);

  @override
  bool matches(T instance) {
    final value = field.get(instance);
    return value is String && value.startsWith(prefix);
  }

  @override
  Map<String, Object?> toWire() => {
    'field': field.pointer,
    'op': 'startsWith',
    'value': prefix,
  };
}

final class ZorphyAnd<T> extends ZorphyFilter<T> {
  final List<ZorphyFilter<T>> filters;

  const ZorphyAnd(this.filters);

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

  const ZorphyOr(this.filters);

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
    final descending = wire['descending'];
    final nullsFirst = wire['nullsFirst'];
    return ZorphySort<T>(
      field: field,
      descending: descending is bool && descending,
      nullsFirst: nullsFirst is bool && nullsFirst,
    );
  }

  /// Orders [a] against [b] by the field.
  ///
  /// Nulls land where [nullsFirst] says — first or last, in either direction.
  /// Presence is compared by the value's natural order when it has one
  /// ([Comparable]); `bool` orders `false` before `true`, and an `enum` orders
  /// by declaration index — a kind with no ordering would otherwise compare
  /// equal to everything and leave the list unsorted (issue #845).
  int compare(T a, T b) {
    final valA = field.get(a);
    final valB = field.get(b);
    if (valA == null && valB == null) return 0;
    if (valA == null) return nullsFirst ? -1 : 1;
    if (valB == null) return nullsFirst ? 1 : -1;
    var result = 0;
    if (valA is Comparable && valB is Comparable) {
      result = valA.compareTo(valB);
    } else if (valA is bool && valB is bool) {
      result = valA == valB ? 0 : (valA ? 1 : -1);
    } else if (valA is Enum && valB is Enum) {
      result = valA.index.compareTo(valB.index);
    }
    return descending ? -result : result;
  }

  /// A new list of [items] ordered by this sort.
  List<T> sort(Iterable<T> items) => items.toList()..sort(compare);
}

/// Both operands Comparable: their ordering.
///
/// `null` when no ordering exists — a `null` field value or a non-Comparable
/// operand. Callers treat that as *no match*: a `null` is absence, never a
/// value that compares equal to 0, so `nextRefreshAtMillis.lessOrEqual(now)`
/// cannot select an entity whose millis were never set (issue #845).
int? _cmp(Object? a, Object? b) {
  if (a is Comparable && b is Comparable) return a.compareTo(b);
  return null;
}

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
  int compare(T a, T b) {
    for (final component in components) {
      final valA = component.get(a);
      final valB = component.get(b);
      if (valA == null && valB == null) continue;
      // Null placement is stated, not implied: it does not flip with
      // [descending], exactly as in [ZorphySort].
      if (valA == null) return nullsFirst ? -1 : 1;
      if (valB == null) return nullsFirst ? 1 : -1;
      var result = 0;
      if (valA is Comparable && valB is Comparable) {
        result = valA.compareTo(valB);
      } else if (valA is bool && valB is bool) {
        result = valA == valB ? 0 : (valA ? 1 : -1);
      } else if (valA is Enum && valB is Enum) {
        result = valA.index.compareTo(valB.index);
      }
      if (result != 0) return descending ? -result : result;
    }
    return 0;
  }

  /// A new list of [items] ordered by this key sort.
  List<T> sort(Iterable<T> items) => items.toList()..sort(compare);
}
