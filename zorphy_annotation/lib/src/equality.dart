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

/// Per-comparison memo for [_deepCollections]. [completed] is keyed by
/// `(pair, depth, generation)` and holds only PURE results (no cycle re-entry
/// in the pair's subtree); [generation] increments and the map is cleared on
/// every cycle re-entry, so no depth-stale or cycle-assumption-dependent entry
/// is ever reused. The earlier memo keyed by pair alone, ignored depth, and
/// kept assumption-dependent entries — which made Set/Map equality
/// order-dependent (coderabbit review finding A, #1467).
class _EqMemo {
  final List<_ObjectPair> inProgress = <_ObjectPair>[];
  final Map<(_ObjectPair, int, int), bool> completed =
      <(_ObjectPair, int, int), bool>{};
  int generation = 0;

  bool? lookup(_ObjectPair pair, int depth) =>
      completed[(pair, depth, generation)];

  void store(_ObjectPair pair, int depth, int entryGeneration, bool value) {
    if (entryGeneration == generation) {
      completed[(pair, depth, generation)] = value;
    }
  }

  void onCycleReentry() {
    generation++;
    completed.clear();
  }
}

/// Deep structural equality with cycle and depth guards (issue #1443).
///
/// Mirrors the proven `query/filter.dart` pattern: a pair already on the
/// current path is a cycle and is assumed equal (the rest of the comparison can
/// still falsify it), decided pure pairs are memoized (keyed by pair, depth and
/// cycle-assumption generation) so shared subtrees cost one comparison, and
/// nesting past [zorphyWireMaxDepth] answers `false` instead of recursing to
/// the stack limit. `ListEquality`/`MapEquality` and the shallow
/// `zorphyCollectionEquals` pair route through the same primitives, so every
/// deep entry point in this library terminates on cyclic input.
bool _deepCollections(Object? a, Object? b, _EqMemo memo, int depth) {
  if (identical(a, b)) return true;
  if (depth > zorphyWireMaxDepth) return false;
  if (a is! List && a is! Map && a is! Set) return a == b;
  if (b is! List && b is! Map && b is! Set) return a == b;
  final pair = _ObjectPair(a as Object, b as Object);
  final decided = memo.lookup(pair, depth);
  if (decided != null) return decided;
  final cycleIndex = memo.inProgress.indexOf(pair);
  if (cycleIndex != -1) {
    // Cycle re-entry: the pair is on the current path. The classic
    // pair-assumption (assume equal) is only sound when both sides' sub-cycles
    // have the same minimal period — a 1-cycle compared to a 2-cycle must not
    // close as equal while hashing differently (review finding, #1467). The
    // re-entry is a cycle assumption: invalidate the memo and bump the
    // generation so no assumption-dependent or depth-stale entry survives
    // (coderabbit finding A).
    final leftCycle = <Object>[
      for (var i = cycleIndex; i < memo.inProgress.length; i++)
        memo.inProgress[i].a,
    ];
    final rightCycle = <Object>[
      for (var i = cycleIndex; i < memo.inProgress.length; i++)
        memo.inProgress[i].b,
    ];
    if (_minimalPeriod(leftCycle) != _minimalPeriod(rightCycle)) return false;
    memo.onCycleReentry();
    return true; // isomorphic cycle: assume equal, may falsify
  }
  memo.inProgress.add(pair);
  final entryGeneration = memo.generation;
  bool result;
  try {
    result = _compareCollections(a, b, memo, depth);
  } finally {
    memo.inProgress.remove(pair);
  }
  memo.store(pair, depth, entryGeneration, result);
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

/// Whether [key] compares by intrinsic `==`/`hashCode` rather than content, so
/// a map's own `containsKey` implements it exactly and the O(1) fast path is
/// safe. Per #1551: `null`, `num`, `String`, `bool`, `Enum` are scalar; every
/// other key (List/Map/Set or a custom object) needs DEEP key matching.
bool _isScalarKey(Object? key) =>
    key == null || key is num || key is String || key is bool || key is Enum;

bool _compareCollections(Object a, Object b, _EqMemo memo, int depth) {
  bool elementEquals(Object? left, Object? right) =>
      _deepCollections(left, right, memo, depth + 1);

  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!elementEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    // Scalar keys (null/num/String/bool/Enum) compare by intrinsic ==/hashCode
    // that the map's own key lookup implements exactly, so keep the O(1)
    // containsKey fast path for them (#1551). Any other key (List/Map/Set or a
    // custom object) needs DEEP key matching: its ==/hashCode are not
    // content-based, so containsKey rejects keys that _deepHashValue treats as
    // equal — the equals/hashCode contract violation (#1551). The consumed-index
    // scan mirrors _setEqualsIn: a candidate is consumed once, so one `b` key
    // cannot be claimed by two `a` keys (a false positive that disagreed with
    // [_deepHash]).
    final deepKeys = <Object?>[];
    for (final key in a.keys) {
      if (_isScalarKey(key)) {
        if (!b.containsKey(key)) return false;
        if (!elementEquals(a[key], b[key])) return false;
      } else {
        deepKeys.add(key);
      }
    }
    if (deepKeys.isEmpty) return true;
    final candidates = b.keys.toList(growable: false);
    final consumed = <int>{};
    for (final key in deepKeys) {
      var matched = -1;
      for (var i = 0; i < candidates.length; i++) {
        if (consumed.contains(i)) continue;
        if (!_deepCollections(key, candidates[i], memo, depth + 1)) continue;
        if (!elementEquals(a[key], b[candidates[i]])) continue; // try next free
        matched = i;
        break;
      }
      if (matched == -1) return false;
      consumed.add(matched);
    }
    return true;
  }
  if (a is Set && b is Set) {
    return _setEqualsIn(a, b, memo, depth);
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
bool _setEqualsIn(Set<Object?> a, Set<Object?> b, _EqMemo memo, int depth) {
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
      if (_deepCollections(element, candidates[i], memo, depth + 1)) {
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
/// with the same cycle and depth guards. A clean-subtree memo (keyed by
/// container and depth) makes a shared DAG linear instead of exponential
/// (coderabbit review finding C, #1467), and an acyclic single-element list
/// that wraps a period-1 cycle is transparent, so it hashes as the cycle
/// (finding B).
int _deepHash(Object? value) =>
    _deepHashValue(value, <Object>{}, 0, _HashCtx()).$1;

/// Sentinels for the guarded hash. A cycle has no finite canonical hash, but
/// two isomorphic cycles must agree, so a re-entry gets one fixed value; the
/// depth sentinel bounds absurd nesting the same way the equals guard does.
const int _cycleHashSentinel = 0x5EEDC0DE;
const int _depthHashSentinel = 0x5EEDD1A5;

/// Per-hash-call state: the clean-subtree memo (container + depth -> hash),
/// populated only for subtrees with no cycle and no depth sentinel, so a shared
/// DAG subtree is hashed once per call instead of once per path.
class _HashCtx {
  final Map<Object, Map<int, int>> cleanMemo = <Object, Map<int, int>>{};
}

(int, bool) _deepHashValue(
  Object? value,
  Set<Object> active,
  int depth,
  _HashCtx ctx,
) {
  if (depth > zorphyWireMaxDepth) return (_depthHashSentinel, false);
  // Finding B: an acyclic single-element list wrapping a period-1 cycle is
  // transparent to equality (equals([c], c) holds for a 1-cycle c), so it must
  // hash as the cycle — the old code wrapped the sentinel one extra level and
  // broke a == b => a.hashCode == b.hashCode.
  if (value is List && !active.contains(value) && value.length == 1) {
    final e = value[0];
    if (!identical(e, value) && _isCycleWrap(e, active, <Object>{})) {
      return _deepHashValue(e, active, depth, ctx);
    }
  }
  if (value is List) {
    if (active.contains(value)) return (_cycleHashSentinel, false);
    final cached = ctx.cleanMemo[value]?[depth];
    if (cached != null) return (cached, true);
    active.add(value);
    final parts = <(int, bool)>[
      for (final e in value) _deepHashValue(e, active, depth + 1, ctx),
    ];
    active.remove(value);
    final h = Object.hashAll(parts.map((p) => p.$1));
    final clean = parts.every((p) => p.$2);
    if (clean) (ctx.cleanMemo[value] ??= <int, int>{})[depth] = h;
    return (h, clean);
  }
  if (value is Map) {
    if (active.contains(value)) return (_cycleHashSentinel, false);
    final cached = ctx.cleanMemo[value]?[depth];
    if (cached != null) return (cached, true);
    active.add(value);
    final parts = <(int, bool)>[
      for (final e in value.entries) ...[
        _deepHashValue(e.key, active, depth + 1, ctx),
        _deepHashValue(e.value, active, depth + 1, ctx),
      ],
    ];
    active.remove(value);
    // Pair each (key, value) before the unordered fold: folding the flat
    // [k1, v1, k2, v2] parts collides maps that differ only by entry pairing
    // (#1573).
    final h = Object.hashAllUnordered([
      for (var i = 0; i < parts.length; i += 2)
        Object.hash(parts[i].$1, parts[i + 1].$1),
    ]);
    final clean = parts.every((p) => p.$2);
    if (clean) (ctx.cleanMemo[value] ??= <int, int>{})[depth] = h;
    return (h, clean);
  }
  if (value is Set) {
    if (active.contains(value)) return (_cycleHashSentinel, false);
    final cached = ctx.cleanMemo[value]?[depth];
    if (cached != null) return (cached, true);
    active.add(value);
    final parts = <(int, bool)>[
      for (final e in value) _deepHashValue(e, active, depth + 1, ctx),
    ];
    active.remove(value);
    final h = Object.hashAllUnordered(parts.map((p) => p.$1));
    final clean = parts.every((p) => p.$2);
    if (clean) (ctx.cleanMemo[value] ??= <int, int>{})[depth] = h;
    return (h, clean);
  }
  return (value?.hashCode ?? 0, true);
}

/// Whether [e] is a period-1 cycle or an acyclic single-element chain that
/// wraps one — the shapes [_deepHashValue] treats as transparent list wraps
/// (finding B). Walks the single-element chain; a cycle that is not a bare
/// self-loop is not a 1-cycle wrap (false), and acyclic chains terminate. The
/// walk is bounded (64): a genuine wrap deeper than that is a pathological
/// edge, and an unbounded walk would recurse to the stack limit on a deep
/// acyclic chain (zorphyWireMaxDepth is 64, so 64 suffices for every real
/// wrap and keeps a 100000-deep acyclic chain from overflowing).
bool _isCycleWrap(
  Object? e,
  Set<Object> active,
  Set<Object> visited, [
  int depth = 0,
]) {
  if (depth > 64) return false;
  if (e is! List || e.length != 1) return false;
  if (identical(e[0], e)) return true; // bare 1-cycle (self-loop)
  if (visited.contains(e) || active.contains(e)) return false;
  visited.add(e);
  final inner = e[0];
  if (inner is List && inner.length == 1) {
    return _isCycleWrap(inner, active, visited, depth + 1);
  }
  return false;
}
