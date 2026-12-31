import 'archetype_bases.dart';
import 'patch.dart';

/// The base every generated `<Name>Patch` extends (ISSUE-007).
///
/// It implements the v3 [ZorphyPatch] algebra (`isEmpty` / `apply` / `compose`
/// / `invert` / `toWire`) the generated class fills in. Implementing
/// [ZorphyPatch] here is what lets a generated patch stand in for the
/// `SubPatch` bound of [PatchNested] — a nested field carries its sub-entity's
/// own generated patch, so that patch has to BE a [ZorphyPatch] of the
/// sub-entity (ISSUE-008).
abstract class PatchBase<TEntity, TEnum extends Enum>
    implements ZorphyPatch<TEntity> {
  /// Creates a patch holding [patchMap], or a fresh mutable map when it is
  /// omitted.
  ///
  /// The no-argument form is what the fluent `with*` builders mutate, so it
  /// allocates per instance. A patch that is meant to be constant — the empty
  /// patch, which must be the O(1) neutral element of `compose` — is built
  /// through [PatchBase.empty] instead.
  PatchBase([Map<TEnum, Object?>? patchMap])
    : patchMap = patchMap ?? <TEnum, Object?>{};

  /// Creates a patch over a shared `const` empty map.
  ///
  /// Const-constructible and allocation-free: the map is the canonical empty
  /// one, so `isEmpty` is `true` for the whole life of the patch and no
  /// mutation is possible. Generated patches expose it as their `.empty`
  /// constructor.
  const PatchBase.empty() : patchMap = const <Never, Never>{};

  /// The field-keyed changes this patch carries.
  final Map<TEnum, Object?> patchMap;

  /// Whether this patch carries at least one change.
  ///
  /// [ZorphyPatch] gives this a body, but `implements` does not inherit it, so
  /// the concrete generated patch would otherwise have to restate a one-line
  /// negation of [isEmpty].
  @override
  bool get isNotEmpty => !isEmpty;

  /// The JSON pointers this patch changes, e.g. `{'/price', '/title'}`.
  ///
  /// Each touched field contributes `/<field>`. A nested field carries a
  /// [PatchNested] whose own sub-patch is a [PatchBase]; its leaf paths are
  /// expanded under the field, so `/address/street` and `/address/city` are
  /// distinct paths and two edits under one object conflict only on the leaf
  /// they share. A whole-value transition (a null on either side, or a fluent
  /// `with*` builder that wrote a raw value) is the field path itself.
  ///
  /// A collection field carrying a [ListPatchDelta] or [MapPatchDelta] expands
  /// to its ELEMENT paths (`/offers/offer-42`, `/scores/a`), so two deltas that
  /// touch different elements are disjoint and compose without a conflict; a
  /// delta that replaces the collection wholesale reports the field itself
  /// (#846).
  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    patchMap.forEach((key, value) {
      final name = wireNameFor(key);
      final nested = value is PatchNested ? value.patch : null;
      // A nested patch is expanded through its own leaf pointers whenever it
      // is a [ZorphyPatch], not only when it is a [PatchBase]: a v3 sub-patch
      // that is a bare delta (a MapPatchDelta/ListPatchDelta) or a hand-rolled
      // ZorphyPatch would otherwise report only the field path and lose its
      // leaves (#1445).
      if (nested is ZorphyPatch) {
        final child = nested.changedPaths;
        if (child.isEmpty) {
          paths.add('/$name');
        } else {
          for (final path in child) {
            paths.add('/$name$path');
          }
        }
      } else if (value is ListPatchDelta) {
        _addRelativePaths(paths, name, value.changedPaths);
      } else if (value is MapPatchDelta) {
        _addRelativePaths(paths, name, value.changedPaths);
      } else if (value is SetPatchDelta) {
        _addRelativePaths(paths, name, value.changedPaths);
      } else {
        paths.add('/$name');
      }
    });
    return paths;
  }

  /// Folds a delta's collection-relative pointers onto its field path.
  ///
  /// The empty pointer IS the collection, so it collapses to `/<field>`;
  /// everything else is appended verbatim (`/<field>/<key>`).
  void _addRelativePaths(Set<String> paths, String name, Set<String> relative) {
    for (final pointer in relative) {
      paths.add(pointer.isEmpty ? '/$name' : '/$name$pointer');
    }
  }

  /// The wire/field name a patch key addresses, e.g. `price` for `Price$.price`.
  ///
  /// Generated patches override this with the enum-member → original-field-name
  /// mapping: reserved names are escaped in the field enum (`name` becomes
  /// `name_`), but [toWire] writes the original name, so a pointer built from
  /// `key.name` alone would not address the wire field. The default keeps
  /// hand-written patches working when a key is not escaped.
  String wireNameFor(TEnum key) => key.name;

  /// The exact set of paths BOTH this patch and [other] change — the conflict
  /// set a three-way sync surfaces as `AppFailure.conflict`.
  ///
  /// Disjoint edits return an empty set; an overlapping scalar or a concurrent
  /// atomic list replacement returns the shared pointer. A whole-value
  /// replacement also conflicts with any edit BENEATH it at a JSON-pointer
  /// token boundary (`/previousAddress` conflicts with
  /// `/previousAddress/street`), while sibling leaves under one object
  /// (`/address/street`, `/address/city`) stay disjoint.
  Set<String> conflictingPaths(PatchBase<TEntity, TEnum> other) {
    final mine = changedPaths;
    final theirs = other.changedPaths;
    final conflicts = <String>{};
    for (final a in mine) {
      for (final b in theirs) {
        final path = zorphyConflictPath(a, b);
        if (path != null) conflicts.add(path);
      }
    }
    return conflicts;
  }

  /// Applies [next] over this patch — the three-way-merge name for [compose].
  ///
  /// This is an ALIAS of [compose] with identical left-to-right semantics
  /// (`apply(x) == next.apply(apply(x))`); it exists so three-way sync reads
  /// naturally without leaving two composition behaviours to tell apart. It
  /// returns the [ZorphyPatch] interface; chain further with [compose], which
  /// is declared on that interface.
  ZorphyPatch<TEntity> composePatches(covariant ZorphyPatch<TEntity> next) =>
      compose(next);

  Map<TEnum, Object?> toPatch() => Map.of(patchMap);

  /// The wire form of this patch: every non-null carried change, keyed by its
  /// wire field name and encoded by [_encodeWireValue].
  ///
  /// A field explicitly set to `null` is a *clear* the patch's own generated
  /// `toWire` may record; this base map keeps the historical behaviour of
  /// omitting it (a null entry is the absence of a change here).
  @override
  Map<String, Object?> toWire() {
    final wire = <String, Object?>{};
    patchMap.forEach((key, value) {
      if (value != null) wire[wireNameFor(key)] = _encodeWireValue(value);
    });
    return wire;
  }

  /// Encodes one patch value into its JSON-compatible wire form.
  ///
  /// Exhaustive by construction: every kind a patch can carry is named, and
  /// anything else is a programming error in the patch, so the fallback throws
  /// [ArgumentError] instead of silently stringifying the value.
  ///
  /// [ZorphyWireEncodable] covers the archetype families AND the patch algebra
  /// in one arm (a `ListPatchDelta`/`MapPatchDelta`/`PatchNested` is a
  /// [ZorphyPatch], so its own wire form is used instead of falling through).
  /// A [Function] value is invoked and its result encoded, and a map with
  /// non-String keys stringifies them, both preserving what the removed
  /// `toJson` did. A [DateTime] keeps its own offset: `toIso8601String` on a
  /// local value carries no `Z`, and `DateTime.parse` reads it back as the same
  /// local instant, so a patch round-trips equal.
  ///
  /// Container recursion carries the live container path ([active], an
  /// identity-keyed set) and the current [depth]. A container nested deeper
  /// than [maxDepth] (default [zorphyWireMaxDepth]) or already on the active
  /// path (a cycle) throws [ArgumentError] instead of recursing without bound,
  /// mirroring [ZorphyIntentDigest]'s canonical JSON — a cyclic or over-deep
  /// payload fails deterministically instead of `StackOverflowError` (#1550).
  ///
  /// A nested [PatchBase] is encoded through this same traversal (carrying
  /// [active] and [depth]) rather than through its own no-argument `toWire()`,
  /// so a cycle that re-enters a patch or a container it holds is detected;
  /// a [ZorphyBoundedWireEncodable] is handed the current [depth]/[maxDepth]
  /// so its bound is not restarted at the archetype boundary. The public
  /// no-argument `toWire()` signatures are unchanged.
  static Object? _encodeWireValue(
    Object? value, {
    int depth = 0,
    int maxDepth = zorphyWireMaxDepth,
    Set<Object>? active,
  }) {
    final path = active ?? Set<Object>.identity();
    switch (value) {
      case null || bool() || int() || String():
        return value;
      case double():
        if (!value.isFinite) {
          throw ArgumentError.value(
            value,
            'value',
            'a non-finite double has no wire form',
          );
        }
        return value;
      case Enum():
        return value.name;
      case DateTime():
        return value.toIso8601String();
      case Uri():
        return value.toString();
      case BigInt():
        return value.toString();
      case ZorphyWireEncodable():
        if (value is PatchBase) {
          // Carry the live active path and depth through a nested patch
          // instead of restarting in its no-argument toWire(): a cycle that
          // re-enters the patch (or a container it holds) is then detected
          // rather than recursing to StackOverflowError, and the depth bound
          // still applies to everything below it.
          _enterWireValueContainer(value, depth, maxDepth, path);
          try {
            final nested = <String, Object?>{};
            value.patchMap.forEach((key, v) {
              if (v != null) {
                nested[value.wireNameFor(key)] = _encodeWireValue(
                  v,
                  depth: depth + 1,
                  maxDepth: maxDepth,
                  active: path,
                );
              }
            });
            return nested;
          } finally {
            path.remove(value);
          }
        }
        if (value is ZorphyBoundedWireEncodable) {
          // Thread the bound across the archetype boundary; the no-argument
          // call would restart the traversal at depth 0.
          return value.toWire(depth: depth, maxDepth: maxDepth);
        }
        return value.toWire();
      // A Function has no wire form: invoking it during serialization (#1445)
      // would run arbitrary code as a side effect of encoding and is never a
      // valid patch value, so it is refused loudly instead.
      case Function():
        throw ArgumentError.value(
          value,
          'value',
          'a Function has no wire form and cannot be serialized',
        );
      case Iterable<Object?>():
        _enterWireValueContainer(value, depth, maxDepth, path);
        try {
          return value
              .map(
                (e) => _encodeWireValue(
                  e,
                  depth: depth + 1,
                  maxDepth: maxDepth,
                  active: path,
                ),
              )
              .toList(growable: false);
        } finally {
          path.remove(value);
        }
      case Map<String, Object?>():
        _enterWireValueContainer(value, depth, maxDepth, path);
        try {
          return <String, Object?>{
            for (final entry in value.entries)
              entry.key: _encodeWireValue(
                entry.value,
                depth: depth + 1,
                maxDepth: maxDepth,
                active: path,
              ),
          };
        } finally {
          path.remove(value);
        }
      case Map<Object?, Object?>():
        _enterWireValueContainer(value, depth, maxDepth, path);
        try {
          return <String, Object?>{
            for (final entry in value.entries)
              entry.key.toString(): _encodeWireValue(
                entry.value,
                depth: depth + 1,
                maxDepth: maxDepth,
                active: path,
              ),
          };
        } finally {
          path.remove(value);
        }
      default:
        throw ArgumentError.value(
          value,
          'value',
          'Unsupported wire value type: ${value.runtimeType}',
        );
    }
  }

  /// Opens [container] on the active wire path, or explains why it may not.
  ///
  /// The depth check comes first (a too-deep graph is reported as such even
  /// when a cycle sits deeper); [path] is an identity-keyed set, so two
  /// distinct containers with equal contents are never mistaken for one
  /// another, and the caller removes [container] on the way out so a shared
  /// (non-cyclic) subtree is not mistaken for a cycle.
  static void _enterWireValueContainer(
    Object container,
    int depth,
    int maxDepth,
    Set<Object> path,
  ) {
    if (depth > maxDepth) {
      throw ArgumentError.value(
        container,
        'value',
        'a patch value nests deeper than maxDepth ($maxDepth)',
      );
    }
    if (!path.add(container)) {
      throw ArgumentError.value(
        container,
        'value',
        'a patch value is a cyclic container: it contains itself',
      );
    }
  }
}
