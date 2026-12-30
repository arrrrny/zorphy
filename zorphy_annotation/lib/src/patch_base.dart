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
  static Object? _encodeWireValue(Object? value) => switch (value) {
    null || bool() || int() || String() => value,
    double() =>
      value.isFinite
          ? value
          : throw ArgumentError.value(
              value,
              'value',
              'a non-finite double has no wire form',
            ),
    Enum() => value.name,
    DateTime() => value.toIso8601String(),
    Uri() => value.toString(),
    BigInt() => value.toString(),
    ZorphyWireEncodable() => value.toWire(),
    // A Function has no wire form: invoking it during serialization (#1445)
    // would run arbitrary code as a side effect of encoding and is never a
    // valid patch value, so it is refused loudly instead.
    Function() => throw ArgumentError.value(
      value,
      'value',
      'a Function has no wire form and cannot be serialized',
    ),
    Iterable<Object?>() => value.map(_encodeWireValue).toList(growable: false),
    Map<String, Object?>() => <String, Object?>{
      for (final entry in value.entries)
        entry.key: _encodeWireValue(entry.value),
    },
    Map<Object?, Object?>() => <String, Object?>{
      for (final entry in value.entries)
        entry.key.toString(): _encodeWireValue(entry.value),
    },
    _ => throw ArgumentError.value(
      value,
      'value',
      'Unsupported wire value type: ${value.runtimeType}',
    ),
  };
}
