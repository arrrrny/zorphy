/// Minimal structural-equality helpers used by the patch and boundary types.
///
/// These replace `package:collection`'s `ListEquality` / `MapEquality` so
/// `zorphy_annotation` carries no `collection` dependency (issue #233, the
/// #176 zero-dependency gate). Only the deep list/map equality the v3 surface
/// needs is implemented; the semantics match `package:collection` for the
/// `Object?` element types used here.
library;

import 'archetype_bases.dart';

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
    return _deepCollections(a, b, <_ObjectPair>[], <_ObjectPair, bool>{}, 0);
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
    return _deepCollections(a, b, <_ObjectPair>[], <_ObjectPair, bool>{}, 0);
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

bool _deepEquals(Object? a, Object? b) =>
    _deepCollections(a, b, <_ObjectPair>[], <_ObjectPair, bool>{}, 0);

/// Identity-keyed pair of objects, used to track collection comparisons.
class _ObjectPair {
  final Object a;
  final Object b;

  const _ObjectPair(this.a, this.b);

  @override
  bool operator ==(Object other) =>
      other is _ObjectPair && identical(a, other.a) && identical(b, other.b);

  @override
  int get hashCode => Object.hash(identityHashCode(a), identityHashCode(b));
}

/// Deep structural equality with cycle and depth guards (issue #1443).
///
/// Mirrors the proven `query/filter.dart` pattern: a pair already on the
/// current path is a cycle and is assumed equal (the rest of the comparison can
/// still falsify it), decided pairs are memoized so shared subtrees cost one
/// comparison, and nesting past [zorphyWireMaxDepth] answers `false` instead of
/// recursing to the stack limit. `ListEquality`/`MapEquality` and the shallow
/// `zorphyCollectionEquals` pair route through the same primitives, so every
/// deep entry point in this library terminates on cyclic input.
bool _deepCollections(
  Object? a,
  Object? b,
  List<_ObjectPair> inProgress,
  Map<_ObjectPair, bool> completed,
  int depth,
) {
  if (identical(a, b)) return true;
  if (depth > zorphyWireMaxDepth) return false;
  if (a is! List && a is! Map && a is! Set) return a == b;
  if (b is! List && b is! Map && b is! Set) return a == b;
  final pair = _ObjectPair(a as Object, b as Object);
  final decided = completed[pair];
  if (decided != null) return decided;
  final cycleIndex = inProgress.indexOf(pair);
  if (cycleIndex != -1) {
    // Cycle re-entry: the pair is on the current path. The classic
    // pair-assumption (assume equal) is only sound when both sides' sub-cycles
    // have the same minimal period — a 1-cycle compared to a 2-cycle must not
    // close as equal while hashing differently (review finding, #1467).
    final leftCycle = <Object>[
      for (var i = cycleIndex; i < inProgress.length; i++) inProgress[i].a,
    ];
    final rightCycle = <Object>[
      for (var i = cycleIndex; i < inProgress.length; i++) inProgress[i].b,
    ];
    if (_minimalPeriod(leftCycle) != _minimalPeriod(rightCycle)) return false;
    return true; // isomorphic cycle: assume equal, may falsify
  }
  inProgress.add(pair);
  bool result;
  try {
    result = _compareCollections(a, b, inProgress, completed, depth);
  } finally {
    inProgress.remove(pair);
  }
  completed[pair] = result;
  return result;
}

/// Minimal period (1..[seq.length]) of [seq] under identity, or [seq.length]
/// when no shorter period fits. A closed cycle's component sequence is
/// periodic under identity because the path revisits the same object
/// instances; this is what makes a re-entry cycle-length-aware — a length-1
/// cycle and a length-2 cycle have different minimal periods and must not
/// compare equal.
int _minimalPeriod(List<Object> seq) {
  final n = seq.length;
  if (n <= 1) return n;
  for (var p = 1; p < n; p++) {
    var ok = true;
    for (var k = 0; k + p < n; k++) {
      if (!identical(seq[k], seq[k + p])) {
        ok = false;
        break;
      }
    }
    if (ok) return p;
  }
  return n;
}

bool _compareCollections(
  Object a,
  Object b,
  List<_ObjectPair> inProgress,
  Map<_ObjectPair, bool> completed,
  int depth,
) {
  bool elementEquals(Object? left, Object? right) =>
      _deepCollections(left, right, inProgress, completed, depth + 1);

  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!elementEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!elementEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) {
    return _setEqualsIn(a, b, inProgress, completed, depth);
  }
  return a == b; // mixed collection types: never equal
}

/// Whether two sets hold deeply equal elements, ignoring iteration order.
///
/// Each element of [a] must consume a DISTINCT element of [b]: a candidate
/// already matched by an earlier element is never reused. A Dart `Set` dedups
/// by `==`/`hashCode`, so two identity-distinct nested collections with equal
/// contents (e.g. a `Set<List<...>>` rebuilt by a wire codec) can coexist; a
/// bare first-match scan would let two `a` elements both match the same `b`
/// candidate and report a false positive that then disagrees with [_deepHash].
/// The consumed-index set keeps `equals` symmetric in its arguments and
/// consistent with the hash — the `==` fast path consumes its match like every
/// other, because identity-distinct copies of one member's contents can
/// coexist in a nested-collection set. The context and depth are shared with
/// the rest of the traversal so a cycle spanning set elements terminates too.
///
/// Worst case O(n²) — the nested scan runs for every non-scalar element. Fine
/// for the small sets value fields typically hold.
bool _setEqualsIn(
  Set<Object?> a,
  Set<Object?> b,
  List<_ObjectPair> inProgress,
  Map<_ObjectPair, bool> completed,
  int depth,
) {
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
    // `consumed` made `_setEqualsIn` report a false positive: an `a` element
    // that merely DEEP-equals the member (`==` on a nested list/map is
    // identity, so a second copy of the same contents sits beside it in the
    // set) claimed it again while `b`'s other member went unmatched — and the
    // verdict then depended on the argument order and disagreed with
    // [_deepHash].
    final exact = indexOf[element];
    if (exact != null && consumed.add(exact)) continue;
    var found = false;
    for (var i = 0; i < candidates.length; i++) {
      if (consumed.contains(i)) continue;
      if (_deepCollections(
        element,
        candidates[i],
        inProgress,
        completed,
        depth + 1,
      )) {
        consumed.add(i);
        found = true;
        break;
      }
    }
    if (!found) return false;
  }
  return true;
}

/// Hash consistent with [_deepEquals]: order-independent, deep per element,
/// with the same cycle and depth guards.
int _deepHash(Object? value) => _deepHashValue(value, <Object>{}, 0);

/// Sentinels for the guarded hash. A cycle has no finite canonical hash, but
/// two isomorphic cycles must agree, so a re-entry gets one fixed value; the
/// depth sentinel bounds absurd nesting the same way the equals guard does.
const int _cycleHashSentinel = 0x5EEDC0DE;
const int _depthHashSentinel = 0x5EEDD1A5;

int _deepHashValue(Object? value, Set<Object> active, int depth) {
  if (depth > zorphyWireMaxDepth) return _depthHashSentinel;
  if (value is List) {
    if (active.contains(value)) return _cycleHashSentinel;
    active.add(value);
    try {
      return Object.hashAll(
        value.map((e) => _deepHashValue(e, active, depth + 1)),
      );
    } finally {
      active.remove(value);
    }
  }
  if (value is Map) {
    if (active.contains(value)) return _cycleHashSentinel;
    active.add(value);
    try {
      return Object.hashAllUnordered(
        value.entries.map(
          (e) => Object.hash(
            _deepHashValue(e.key, active, depth + 1),
            _deepHashValue(e.value, active, depth + 1),
          ),
        ),
      );
    } finally {
      active.remove(value);
    }
  }
  if (value is Set) {
    if (active.contains(value)) return _cycleHashSentinel;
    active.add(value);
    try {
      return Object.hashAllUnordered(
        value.map((e) => _deepHashValue(e, active, depth + 1)),
      );
    } finally {
      active.remove(value);
    }
  }
  return value?.hashCode ?? 0;
}
