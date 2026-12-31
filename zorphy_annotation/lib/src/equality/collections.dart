/// Collection equality and hashing: the shallow pair
/// (`zorphyCollectionEquals` / `zorphyCollectionHash`) and the
/// `ListEquality` / `MapEquality` comparators (issue #1718).
///
/// Part of `equality.dart`; see that library for the facade these
/// bodies sit behind.
part of '../equality.dart';

/// Compares two lists element-by-element (recursively for nested lists/maps).
class ListEquality<T> {
  /// Creates a list-equality comparator.
  const ListEquality();

  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;

  /// Whether [a] and [b] are deeply equal.
  ///
  /// Delegates to the shared cycle/depth-guarded comparison so a cyclic input
  /// terminates instead of recursing to the stack limit (issue #1443).
  bool equals(List<Object?>? a, List<Object?>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return _deepEqualsWithHashGate(a, b);
  }

  /// Hash of [list] consistent with [equals].
  int hash(Object? list) =>
      list is List ? _deepHash(list) : (list == null ? 0 : list.hashCode);
}

/// Compares two maps entry-by-entry (recursively for nested lists/maps).
class MapEquality<K, V> {
  /// Creates a map-equality comparator.
  const MapEquality();

  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;

  /// Whether [a] and [b] are deeply equal.
  ///
  /// Delegates to the shared cycle/depth-guarded comparison so a cyclic input
  /// terminates instead of recursing to the stack limit (issue #1443).
  bool equals(Map<Object?, Object?>? a, Map<Object?, Object?>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    return _deepEqualsWithHashGate(a, b);
  }

  /// Hash of [map] consistent with [equals].
  int hash(Object? map) =>
      map is Map ? _deepHash(map) : (map == null ? 0 : map.hashCode);
}

/// Shallow content equality for snapshotted outer collections.
bool zorphyCollectionEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List<Object?> && b is List<Object?>) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
  if (a is Set<Object?> && b is Set<Object?>) {
    if (a.length != b.length) return false;
    return a.every(b.contains);
  }
  if (a is Map<Object?, Object?> && b is Map<Object?, Object?>) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

/// Hash compatible with [zorphyCollectionEquals].
int zorphyCollectionHash(Object? value) {
  if (value is List<Object?>) return Object.hashAll(value);
  if (value is Set<Object?>) return Object.hashAllUnordered(value);
  if (value is Map<Object?, Object?>) {
    return Object.hashAllUnordered(
      value.entries.map((e) => Object.hash(e.key, e.value)),
    );
  }
  return value.hashCode;
}
