/// Minimal structural-equality helpers used by the patch and boundary types.
///
/// These replace `package:collection`'s `ListEquality` / `MapEquality` so
/// `zorphy_annotation` carries no `collection` dependency (issue #233, the
/// #176 zero-dependency gate). Only the deep list/map equality the v3 surface
/// needs is implemented; the semantics match `package:collection` for the
/// `Object?` element types used here.
library;

/// Deep structural equality for [List]s.
const ListEquality<Object?> _listEquality = ListEquality<Object?>();

/// Deep structural equality for [Map]s.
const MapEquality<Object?, Object?> _mapEquality =
    MapEquality<Object?, Object?>();

/// Compares two lists element-by-element (recursively for nested lists/maps).
class ListEquality<T> {
  /// Creates a list-equality comparator.
  const ListEquality();

  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;

  /// Whether [a] and [b] are deeply equal.
  bool equals(List<Object?>? a, List<Object?>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }

  /// Hash of [list] consistent with [equals].
  int hash(Object? list) => list is List
      ? Object.hashAll(list.map(_deepHash))
      : (list == null ? 0 : list.hashCode);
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
  bool equals(Map<Object?, Object?>? a, Map<Object?, Object?>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key)) return false;
      if (!_deepEquals(entry.value, b[entry.key])) return false;
    }
    return true;
  }

  /// Hash of [map] consistent with [equals].
  int hash(Object? map) => map is Map
      ? Object.hashAllUnordered(
          map.entries.map(
            (e) => Object.hash(_deepHash(e.key), _deepHash(e.value)),
          ),
        )
      : (map == null ? 0 : map.hashCode);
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
  if (value is Set<Object?>) {
    return value.fold<int>(0, (hash, element) => hash + element.hashCode);
  }
  if (value is Map<Object?, Object?>) {
    return value.entries.fold<int>(
      0,
      (hash, entry) => hash + Object.hash(entry.key, entry.value),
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

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) return _listEquality.equals(a, b);
  if (a is Map && b is Map) return _mapEquality.equals(a, b);
  if (a is Set && b is Set) return _setEquals(a, b);
  return a == b;
}

/// Whether two sets hold deeply equal elements, ignoring iteration order.
///
/// Each element of [a] must consume a DISTINCT element of [b]: a candidate
/// already matched by an earlier element is never reused. A Dart `Set` dedups
/// by `==`/`hashCode`, so two identity-distinct nested collections with equal
/// contents (e.g. a `Set<List<...>>` rebuilt by a wire codec) can coexist; a
/// bare first-match scan would let two `a` elements both match the same `b`
/// candidate and report a false positive that then disagrees with [_setHash].
/// The consumed-index set keeps `equals` symmetric in its arguments and
/// consistent with the hash — the `==` fast path consumes its match like every
/// other, because identity-distinct copies of one member's contents can
/// coexist in a nested-collection set.
///
/// Worst case O(n²) — the nested scan runs for every non-scalar element. Fine
/// for the small sets value fields typically hold.
bool _setEquals(Set<Object?> a, Set<Object?> b) {
  if (a.length != b.length) return false;
  // Materialize the right-hand side ONCE: the scan needs an indexable view, and
  // rebuilding it inside the element loop turned an O(n) up-front cost into n
  // allocations for an already O(n²) total.
  final candidates = b.toList(growable: false);
  // Each candidate's position keyed by the relation `Set.contains` uses
  // (`==`/`hashCode`), so the fast path below can name the member it matched.
  final indexOf = <Object?, int>{
    for (var i = 0; i < candidates.length; i++) candidates[i]: i,
  };
  final consumed = <int>{};
  for (final element in a) {
    // An `==` match is a match, so it consumes that member. Leaving it out of
    // `consumed` made `_setEquals` report a false positive: an `a` element that
    // merely DEEP-equals the member (`==` on a nested list/map is identity, so
    // a second copy of the same contents sits beside it in the set) claimed it
    // again while `b`'s other member went unmatched — and the verdict then
    // depended on the argument order and disagreed with [_setHash].
    final exact = indexOf[element];
    if (exact != null && consumed.add(exact)) continue;
    var found = false;
    for (var i = 0; i < candidates.length; i++) {
      if (consumed.contains(i)) continue;
      if (_deepEquals(element, candidates[i])) {
        consumed.add(i);
        found = true;
        break;
      }
    }
    if (!found) return false;
  }
  return true;
}

/// Hash consistent with [_setEquals]: order-independent, deep per element.
int _setHash(Set<Object?> value) =>
    Object.hashAllUnordered(value.map(_deepHash));

int _deepHash(Object? value) {
  if (value is List) return _listEquality.hash(value);
  if (value is Map) return _mapEquality.hash(value);
  if (value is Set) return _setHash(value);
  return value?.hashCode ?? 0;
}
