/// Deep hashing: the cycle/depth-sentinel guarded `_deepHash` and
/// `_deepHashValue`, the clean-subtree memo, and the cycle-wrap
/// detector (issue #1718).
///
/// Part of `equality.dart`; see that library for the facade these
/// bodies sit behind.
part of '../equality.dart';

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
