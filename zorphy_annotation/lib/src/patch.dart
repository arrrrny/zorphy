import 'package:meta/meta.dart';

import 'archetype_bases.dart';
import 'equality.dart';

part 'patch_values.dart';
part 'list_patch_op.dart';
part 'map_patch_op.dart';
part 'list_patch_delta.dart';
part 'map_patch_delta.dart';
part 'set_patch_op.dart';
part 'set_patch_delta.dart';

/// Escapes [key] as one RFC 6901 JSON Pointer token: `~` becomes `~0`, then
/// `/` becomes `~1`.
///
/// The single implementation behind `ZorphyPatchWire.pointerToken`,
/// [MapPatchDelta.changedPaths] and [SetPatchDelta.changedPaths]; the private
/// copies these used to carry in `map_patch_delta.dart` and `wire_member.dart`
/// are gone (#1462) so the three cannot drift.
@internal
String zorphyPointerToken(Object? key) =>
    key.toString().replaceAll('~', '~0').replaceAll('/', '~1');

/// Deep structural equality for lists of patch items, used by
/// [ListReplaceAll.operator ==].
final _listEquality = const ListEquality<Object?>();

/// Deep structural equality for one patch element or value.
///
/// The deltas compare carried elements and map values with this instead of
/// `==`: a nested `List`/`Map`/`Set` rebuilt by a wire codec or a copy is a
/// different instance holding the same contents, and a shallow compare turns
/// that into a spurious patch op (#1197). `equality.dart` owns the semantics
/// (`List`, `Map` and `Set` recursively, `==` for every other value); its
/// `_deepEquals` is library-private, so this mirrors the public entry point.
bool _deepEquals(Object? a, Object? b) => ZorphyCollections.equals(a, b);

/// Deep structural equality for maps of patch entries, used by
/// [MapReplaceAll.operator ==].
final _mapEquality = const MapEquality<Object?, Object?>();

/// A partial update of a value of type [T] — the v3 patch contract.
///
/// A patch is a *value*: it holds the field changes to apply, knows whether it
/// carries any change at all, can be chained with another patch of the same
/// [T], can be turned back into the patch that undoes it, and can be rendered
/// as a wire map. Generated `<Name>Patch` classes implement this interface
/// (ISSUE-007); the sealed field-level shapes it composes with — [PatchValue],
/// [PatchNested], [ListPatchOp], [MapPatchOp] — live in this same library.
///
/// ## Algebraic laws
///
/// An implementation is expected to satisfy the following laws. They are the
/// contract consumers (draft coalescing, undo, transport) rely on, and they are
/// stated extensionally — two patches are the same when they agree on every
/// input, not when their fields match.
///
/// - **Identity.** There is an empty patch (`isEmpty == true`) that is the
///   neutral element of [compose]: `empty.compose(p)` and `p.compose(empty)`
///   both behave like `p`.
/// - **Associativity of [compose].** For patches `a`, `b`, `c` of the same
///   [T]: `(a.compose(b)).compose(c)` and `a.compose(b.compose(c))` behave
///   alike.
/// - **Composition order.** [compose] threads left to right:
///   `(a.compose(b)).apply(x) == b.apply(a.apply(x))`.
/// - **Invert round-trip.** [invert] captures what it needs from the value it
///   is handed: `p.invert(x).apply(p.apply(x)) == x`.
/// - **Empty is a zero-copy no-op.** When [isEmpty] is true, [apply] returns
///   the target itself (`identical`), so a caller can skip the update.
///
/// [compose] takes its argument covariantly so an implementation may narrow it
/// to its own patch type — a generated `ProductPatch` composes
/// `ProductPatch`s and keeps its static type through the chain.
abstract interface class ZorphyPatch<T> implements ZorphyWireEncodable {
  /// Whether this patch carries no change at all.
  ///
  /// An empty patch must be a zero-copy no-op: [apply] returns the target
  /// itself.
  bool get isEmpty;

  /// Whether this patch carries at least one change.
  bool get isNotEmpty => !isEmpty;

  /// Returns [target] with this patch applied.
  ///
  /// The target is never mutated.
  T apply(T target);

  /// Returns the patch that applies this patch first and then [next].
  ///
  /// The result satisfies the composition law
  /// `apply(x) == next.apply(apply(x))`.
  ZorphyPatch<T> compose(covariant ZorphyPatch<T> next);

  /// Returns the patch that undoes this one for a value that was [before].
  ///
  /// Implementations capture whatever prior state they need from [before], so
  /// the round-trip `invert(x).apply(p.apply(x)) == x` holds.
  ZorphyPatch<T> invert(T before);

  /// The wire form of this patch: the field changes it carries, keyed by the
  /// field name they belong to.
  @override
  Map<String, Object?> toWire();

  /// The JSON pointers this patch changes, e.g. `{'/price', '/title'}`.
  ///
  /// A field carrying a collection delta expands to its ELEMENT pointers
  /// (`/offers/offer-42`), so two deltas that touch different elements are
  /// disjoint and compose without a conflict; a whole-value replacement
  /// reports the field itself (#846, #1001).
  Set<String> get changedPaths;
}

extension ZorphyPatchAlgebra<T> on ZorphyPatch<T> {
  /// The exact intersection of this patch's and [other]'s changed paths.
  ///
  /// Comparison is at JSON-pointer token boundaries: a whole-value
  /// replacement (`/offers`) conflicts with an element edit beneath it
  /// (`/offers/offer-42`), while two edits of different elements are disjoint
  /// (#1001).
  Set<String> conflictingPaths(ZorphyPatch<T> other) {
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

  /// Three-way name for [compose], with the same left-to-right semantics.
  ZorphyPatch<T> composePatches(ZorphyPatch<T> next) => compose(next);

  /// [current] itself when this patch is [isEmpty], and `apply(current)`
  /// otherwise.
  ///
  /// The empty patch is a zero-copy no-op ([ZorphyPatch.apply] returns the
  /// target itself), so a refresh loop can write
  /// `next = patch.applyIfPresent(current)` and let a no-change pass through
  /// without a store write or a subscriber notification — the boilerplate
  /// `if (patch.isEmpty) return prev; return patch.apply(prev);` every
  /// consumer writes today (#846).
  T applyIfPresent(T current) => isEmpty ? current : apply(current);
}
