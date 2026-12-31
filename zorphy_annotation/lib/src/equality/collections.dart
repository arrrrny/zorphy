/// Collection equality comparators and the deep-equality entry point (partition of equality.dart).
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

/// Shadow-proof static access to the collection equality/hash helpers.
///
/// Generated `operator ==` / `hashCode` reference these through the class
/// name so an entity field literally named `zorphyCollectionEquals` or
/// `zorphyCollectionHash` cannot shadow the top-level helper and break the
/// build (the bare identifier would resolve to the instance field).
///
/// This is the DEEP pair: a generated `==` must compare a collection field by
/// CONTENT at every level (#285, #294), because a snapshotted collection — and
/// every collection a wire codec rebuilds — is a different instance on every
/// value. [`zorphyCollectionEquals`] is the SHALLOW pair and stays that way: it
/// backs the patch-diff emitters, where a nested-instance difference is a
/// conservative extra op rather than a wrong answer, and a cheap comparison of
/// the outer layer is what a diff wants. Routing this entry point through the
/// shallow pair made a `Map<String, Object?>` payload holding a nested map
/// compare by identity, so a record that survived a JSON round trip printed
/// identically and compared unequal (surfaced by zuraffa_codegen#145).
abstract final class ZorphyCollections {
  static bool equals(Object? a, Object? b) => _deepEquals(a, b);

  static int hash(Object? value) => _deepHash(value);
}

bool _deepEquals(Object? a, Object? b) => _deepEqualsWithHashGate(a, b);

/// Deep equality that upholds the `==`/`hashCode` contract against [_deepHash].
///
/// The coinductive comparison closes isomorphic cycles equal, but the cyclic
/// hash is path-sensitive: a self-loop `c = [c, 0]` and its `[c, 0]` twin
/// reach the same cycle at different depths, and a 2-cycle wrapped in a
/// single-element list hashes one sentinel layer deeper. Such a pair used to
/// compare equal while hashing apart, so a patch op carrying it compared equal
/// with a different `hashCode` (review finding, PR #1617). An equal verdict on
/// a collection is therefore confirmed against [_deepHash] — the exact function
/// every `hashCode` calls — so `equals` can never accept a pair that hashes
/// apart. A non-collection left operand keeps the plain `a == b` fallback:
/// asymmetric equality is the scalar's own contract (its `hashCode` may differ
/// from the right operand's while still preserving argument order).
bool _deepEqualsWithHashGate(Object? a, Object? b) {
  if (!_deepCollections(a, b, _EqMemo(), 0)) return false;
  if (a is! List && a is! Map && a is! Set) return true;
  return _deepHash(a) == _deepHash(b);
}
