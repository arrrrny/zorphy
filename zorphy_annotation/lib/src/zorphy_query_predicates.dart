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
  /// Each distinct node is validated once: a `visited` set short-circuits
  /// already-validated subgraphs, so a shared diamond DAG costs O(V + E) in
  /// this walk instead of re-traversing shared branches exponentially (#1549).
  static void _checkNestedWire(Map<String, Object?> wire, int maxDepth) {
    final views = <Object, Map<String, Object?>>{};
    final visited = <Map<String, Object?>>{};
    final pending = <(Map<String, Object?>, int, bool)>[(wire, 0, false)];
    final onPath = <Map<String, Object?>>{};
    while (pending.isNotEmpty) {
      final (node, depth, leaving) = pending.removeLast();
      if (leaving) {
        onPath.remove(node);
        visited.add(node);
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
      if (visited.contains(node)) continue; // validated once — do not re-walk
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
