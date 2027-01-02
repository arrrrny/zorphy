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
/// These live BESIDE the v2-era `ZorphyDescriptorField` (formerly `Field`) /
/// `Filter` / `Sort` in
/// `src/query/` — the v2 types are EXPORTED legacy surface (kept for the
/// migrator and the legacy query AST, not unexported as an older comment
/// claimed), and the descriptor layer bound them until the v4 migration to
/// [ZorphyField] (issue #1462). Nothing in THIS library references them.
library;

import 'archetype_bases.dart';
import 'equality.dart';
import 'query/compare.dart';
import 'zorphy_field.dart';

part 'zorphy_predicates_operators.dart';
part 'zorphy_predicates_combinators.dart';

/// Reads a boolean wire flag, rejecting a non-null non-bool value with a
/// [FormatException] instead of coercing it (issue #1444). A missing/null
/// flag takes [defaultValue].
bool _wireBoolFlag(
  Object? value,
  Map<String, Object?> wire,
  String key, {
  bool defaultValue = false,
}) {
  if (value == null) return defaultValue;
  if (value is bool) return value;
  throw FormatException(
    'Invalid ZorphyFilter wire ($key must be a bool, got ${value.runtimeType}): $wire',
  );
}

/// Predicate builders on [ZorphyField], extracted here so that
/// `zorphy_field.dart` need not import this library (issue #1578 — the
/// 2-file import cycle). The builders remain callable through the barrel:
/// `zorphy_annotation.dart` and `zorphy.dart` both re-export this library.
extension ZorphyFieldPredicatesX<T extends Object?, V extends Object?>
    on ZorphyField<T, V> {
  /// Matches when the field equals [value].
  ZorphyFilter<T> equals(V value) => ZorphyEquals<T, V>(this, value);

  /// Matches when the field differs from [value].
  ZorphyFilter<T> notEquals(V value) => ZorphyNotEquals<T, V>(this, value);

  /// Matches when the field is one of [values].
  ZorphyFilter<T> isIn(Iterable<V> values) =>
      ZorphyIn<T, V>(this, List<V>.unmodifiable(values));

  /// Matches when the field is one of [values] — the `Set`-typed spelling of
  /// [isIn] for a membership query over a closed kind (an enum, a status flag,
  /// a seller id), where the caller naturally holds a set (issue #845).
  ///
  /// Emits the same `in` wire op as [isIn], so a remote datasource sees one
  /// predicate shape either way.
  ZorphyFilter<T> oneOf(Set<V> values) =>
      ZorphyIn<T, V>(this, List<V>.unmodifiable(values));

  /// Matches when the field is absent (`null` at runtime).
  ZorphyFilter<T> isNull() => ZorphyIsNull<T>(this);

  /// Matches when the field is present (non-`null` at runtime).
  ZorphyFilter<T> isNotNull() => ZorphyIsNotNull<T>(this);

  /// An ascending order over this field.
  ///
  /// [nullsFirst] states where a `null` value lands: `false` (the default)
  /// sorts nulls after every present value, `true` sorts them before — the
  /// placement is a caller decision, never a side effect of the direction
  /// (issue #845).
  ZorphySort<T> asc({bool nullsFirst = false}) =>
      ZorphySort<T>(field: this, descending: false, nullsFirst: nullsFirst);

  /// A descending order over this field; [nullsFirst] as in [asc].
  ZorphySort<T> desc({bool nullsFirst = false}) =>
      ZorphySort<T>(field: this, descending: true, nullsFirst: nullsFirst);

  /// Matches when this field's value — or any element of it, when the value
  /// is an [Iterable] — matches [inner], a predicate over the nested value
  /// (issue #303).
  ///
  /// [inner] is `ZorphyFilter<dynamic>`, not `ZorphyFilter<V>`: a scalar `V`
  /// and an element of an `Iterable<V>` both erase to `dynamic`, the only
  /// common supertype — tightening it would break the iterable case.
  ZorphyFilter<T> nested(ZorphyFilter<dynamic> inner) =>
      ZorphyNested<T, V>(this, inner);
}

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
        caseSensitive: _wireBoolFlag(
          caseSensitive,
          wire,
          'caseSensitive',
          defaultValue: true,
        ),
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
  ///
  /// Every `Map` child is normalized to a string-keyed view and the same
  /// original always yields the same view, so cycle detection by identity also
  /// catches an untyped `Map<dynamic, dynamic>` child that references itself
  /// (issue #1444 — the old `is Map<String, Object?>` check skipped it).
  ///
  /// Each distinct node's subtree height is memoized bottom-up on leaving:
  /// revisiting a shared node checks `depth + height[node] > maxDepth` in O(1),
  /// so an asymmetric diamond DAG cannot bypass `maxDepth` when first reached
  /// via a shallower branch while keeping total walk cost O(V + E) (#1549).
  static void _checkNestedWire(Map<String, Object?> wire, int maxDepth) {
    final views = <Object, Map<String, Object?>>{};
    final height = <Map<String, Object?>, int>{};
    final pending = <(Map<String, Object?>, int, bool)>[(wire, 0, false)];
    final onPath = <Map<String, Object?>>{};
    while (pending.isNotEmpty) {
      final (node, depth, leaving) = pending.removeLast();
      if (leaving) {
        onPath.remove(node);
        var maxChild = -1;
        for (final child in _wireChildren(node, views)) {
          final ch = height[child] ?? 0;
          if (ch > maxChild) maxChild = ch;
        }
        height[node] = maxChild + 1;
        continue;
      }
      if (depth > maxDepth) {
        throw _badWire(
          node,
          'the nested filter exceeds the remaining maxDepth $maxDepth',
        );
      }
      if (onPath.contains(node)) {
        throw _badWire(node, 'the filter wire is cyclic');
      }
      final knownHeight = height[node];
      if (knownHeight != null) {
        if (depth + knownHeight > maxDepth) {
          throw _badWire(
            node,
            'the nested filter exceeds the remaining maxDepth $maxDepth',
          );
        }
        continue;
      }
      onPath.add(node);
      pending.add((node, depth, true));
      for (final child in _wireChildren(node, views)) {
        pending.add((child, depth + 1, false));
      }
    }
  }

  /// The child wires a filter wire nests: `filter` for `not` / `nested`, and
  /// each element of `filters` for `and` / `or`. An untyped `Map` child is
  /// normalized to a string-keyed view, cached per original in [views] so
  /// cycle detection by identity still sees it (issue #1444).
  static Iterable<Map<String, Object?>> _wireChildren(
    Map<String, Object?> wire,
    Map<Object, Map<String, Object?>> views,
  ) sync* {
    Map<String, Object?>? asWire(Object? child) {
      if (child is Map<String, Object?>) return child; // typed: identity
      if (child is! Map) return null;
      return views.putIfAbsent(child, () {
        final result = <String, Object?>{};
        for (final entry in child.entries) {
          final key = entry.key;
          if (key is! String) return <String, Object?>{'__invalid__': child};
          result[key] = entry.value;
        }
        return result;
      });
    }

    switch (wire['op']) {
      case 'not' || 'nested':
        final child = asWire(wire['filter']);
        if (child != null) yield child;
      case 'and' || 'or':
        final children = wire['filters'];
        if (children is List) {
          for (final child in children) {
            final wired = asWire(child);
            if (wired != null) yield wired;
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
