import 'equality.dart';

/// Deep structural equality for lists of patch items, used by
/// [ListReplaceAll.operator ==].
final _listEquality = const ListEquality<Object?>();

/// Deep structural equality for maps of patch entries, used by
/// [MapReplaceAll.operator ==].
final _mapEquality = const MapEquality<Object?, Object?>();

/// Patch interface for Zorphy code generation
///
/// This is used by generated Patch classes to provide a common interface
/// for partial updates to objects.
abstract class Patch<T> {
  /// Applies this patch to the given entity
  T applyTo(T entity);

  /// Creates a patch from a JSON map
  static Patch<T> fromJson<T>(Map<String, dynamic> json) {
    throw UnimplementedError(
      'fromJson must be implemented by generated Patch classes',
    );
  }
}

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
abstract interface class ZorphyPatch<T> {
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
  Map<String, Object?> toWire();

  /// The JSON pointers this patch changes, e.g. `{'/price', '/title'}`.
  ///
  /// A field carrying a collection delta expands to its ELEMENT pointers
  /// (`/offers/offer-42`), so two deltas that touch different elements are
  /// disjoint and compose without a conflict; a whole-value replacement
  /// reports the field itself (#846, #1001).
  ///
  /// This is an INTERFACE member (it used to be supplied by the
  /// [ZorphyPatchAlgebra] extension): a class that `implements ZorphyPatch`
  /// directly must provide it, because `implements` inherits no body. Extend
  /// `PatchBase` to keep the default field-keyed implementation.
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

/// A single field's contribution to a patch: either "leave it alone" or
/// "set it to this value".
///
/// Sealed, so a `switch` over it is exhaustive — the shape a generated patch
/// emits per field. `unchanged` is the default for a field a patch does not
/// touch, which is what keeps an untouched field out of [ZorphyPatch.toWire].
///
/// ```dart
/// switch (patch.name) {
///   case PatchUnchanged<String>():
///     break; // keep the target's value
///   case PatchSet<String>(:final value):
///     target = target.copyWith(name: value);
/// }
/// ```
sealed class PatchValue<V> {
  const PatchValue();

  /// The field is not part of this patch.
  const factory PatchValue.unchanged() = PatchUnchanged<V>;

  /// The field is set to [value] by this patch.
  const factory PatchValue.set(V value) = PatchSet<V>;

  /// The field is edited operationally by [delta] instead of being replaced.
  ///
  /// The delta is the field's own collection delta ([ListPatchDelta] for a
  /// list, [MapPatchDelta] for a map), so a 200-element listing where one
  /// element changed travels as one element operation instead of the whole
  /// collection (#846, #1001).
  const factory PatchValue.delta(ZorphyPatch<V> delta) = PatchDelta<V>;

  /// Whether this value leaves the field alone.
  bool get isUnchanged => this is PatchUnchanged<V>;

  /// Whether this value sets the field.
  bool get isSet => this is PatchSet<V>;

  /// Whether this value edits the field through a [PatchDelta].
  bool get isDelta => this is PatchDelta<V>;

  /// The value this patch sets, or `null` when [isUnchanged] or [isDelta].
  ///
  /// A set value is allowed to be `null` itself — [isSet] is what tells the
  /// two cases apart.
  V? get valueOrNull => switch (this) {
    PatchUnchanged<V>() => null,
    PatchSet<V>(:final value) => value,
    PatchDelta<V>() => null,
  };

  /// The delta this value carries, or `null` when it is not a [PatchDelta].
  ZorphyPatch<V>? get deltaOrNull => switch (this) {
    PatchUnchanged<V>() || PatchSet<V>() => null,
    PatchDelta<V>(:final delta) => delta,
  };

  /// The JSON pointers this field-level value touches, relative to its field.
  ///
  /// An empty pointer is the field itself (a whole-value set), while a delta
  /// contributes its element-level pointers (`/offer-42`) so two deltas that
  /// touch different elements stay disjoint (#846, #1001).
  Set<String> get changedPaths => switch (this) {
    PatchUnchanged<V>() => const <String>{},
    PatchSet<V>() => const <String>{''},
    PatchDelta<V>(:final delta) => _deltaChangedPaths(delta),
  };

  /// Composes [next] over this field value.
  ///
  /// The result satisfies
  /// `apply(x) == next.apply(compose(next).apply(x))` for the field: two
  /// deltas concatenate, a delta after a set is folded eagerly, and a later
  /// set wins over an earlier delta.
  PatchValue<V> compose(PatchValue<V> next) {
    if (next.isUnchanged) return this;
    if (next.isSet) return next;
    final nextDelta = next.deltaOrNull!;
    if (isUnchanged) return next;
    if (isDelta) return PatchValue<V>.delta(deltaOrNull!.compose(nextDelta));
    return PatchValue<V>.set(nextDelta.apply(valueOrNull as V));
  }

  /// Bridges both shapes to a result of type [R]: [onUnchanged] for
  /// [PatchUnchanged], [onSet] with the value for [PatchSet], and [onDelta]
  /// with the delta for [PatchDelta].
  ///
  /// [onDelta] is optional so the two-arm call sites keep working; folding a
  /// delta without it is a loud [UnsupportedError], never a silent drop.
  R fold<R>(
    R Function() onUnchanged,
    R Function(V value) onSet, {
    R Function(ZorphyPatch<V> delta)? onDelta,
  }) => switch (this) {
    PatchUnchanged<V>() => onUnchanged(),
    PatchSet<V>(:final value) => onSet(value),
    PatchDelta<V>(:final delta) =>
      onDelta == null
          ? throw UnsupportedError(
              'fold() without an onDelta arm cannot fold a delta: $delta',
            )
          : onDelta(delta),
  };
}

/// The `unchanged` [PatchValue]: the field is left as it is.
final class PatchUnchanged<V> extends PatchValue<V> {
  const PatchUnchanged();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchUnchanged<V> && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'PatchValue<$V>.unchanged()';
}

/// The `set` [PatchValue]: the field takes [value].
final class PatchSet<V> extends PatchValue<V> {
  const PatchSet(this.value);

  /// The value this patch sets. It may be `null` for a nullable field.
  final V value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchSet<V> &&
          runtimeType == other.runtimeType &&
          other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'PatchValue<$V>.set($value)';
}

/// The `delta` [PatchValue]: the field is edited by [delta] instead of being
/// replaced.
///
/// The delta is a [ZorphyPatch] of the field's own type, so a list field holds
/// a [ListPatchDelta] and a map field a [MapPatchDelta].
final class PatchDelta<V> extends PatchValue<V> {
  const PatchDelta(this.delta);

  /// The element-level delta this patch applies to the field.
  final ZorphyPatch<V> delta;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchDelta<V> &&
          runtimeType == other.runtimeType &&
          other.delta == delta;

  @override
  int get hashCode => delta.hashCode;

  @override
  String toString() => 'PatchValue<$V>.delta($delta)';
}

/// The element-level pointers a delta touches, relative to its field.
///
/// A delta of a known collection kind answers its own `changedPaths`; any
/// other [ZorphyPatch] is treated as a whole-value replacement, whose pointer
/// is the field itself.
Set<String> _deltaChangedPaths(ZorphyPatch<Object?> delta) {
  if (delta is ListPatchDelta<Object?>) return delta.changedPaths;
  if (delta is MapPatchDelta<Object?, Object?>) return delta.changedPaths;
  return const <String>{''};
}

/// The conflicting JSON pointer of two changed paths, or `null` when they are
/// disjoint.
///
/// Comparison is at JSON-pointer token boundaries: `/a` and `/a/b` conflict
/// (a replacement of `/a` discards the edit beneath it), but `/a/b` and `/a/c`
/// do not. When one path is an ancestor of the other, the ancestor is returned
/// — it names the whole value whose replacement loses the edit.
String? zorphyConflictPath(String a, String b) {
  if (a == b) return a;
  if (a.startsWith('$b/')) return b;
  if (b.startsWith('$a/')) return a;
  return null;
}

/// A patch for one nested field of a parent patch: it carries the patch that
/// applies to the nested value instead of the nested value itself.
///
/// [Sub] is the nested value's type and [SubPatch] the patch type applied to
/// it; the bound `SubPatch extends ZorphyPatch<Sub>` is what lets a parent
/// patch declare a precise nested patch type and still treat the field as an
/// ordinary [ZorphyPatch] of the nested value. Every member delegates to
/// [patch], so a nested patch composes, inverts and renders exactly like the
/// patch it wraps.
///
/// It also implements the legacy [Patch] surface, because that is the arm a
/// generated `patchWith` resolves a carried field through: the parent patch
/// puts one of these in its field map and the entity applies it to its own
/// sub-value (ISSUE-008).
final class PatchNested<Sub, SubPatch extends ZorphyPatch<Sub>>
    implements ZorphyPatch<Sub>, Patch<Sub> {
  const PatchNested(this.patch);

  /// The patch applied to the nested value.
  final SubPatch patch;

  @override
  bool get isEmpty => patch.isEmpty;

  @override
  bool get isNotEmpty => patch.isNotEmpty;

  @override
  Sub apply(Sub target) => patch.apply(target);

  /// The legacy [Patch] entry point: same behaviour as [apply].
  @override
  Sub applyTo(Sub entity) => apply(entity);

  /// Composes exactly like the wrapped patch: a [next] that is itself a
  /// [PatchNested] of the same [Sub] is unwrapped first, so a delegate
  /// narrowing [compose]'s parameter to its own patch type still receives a
  /// patch of that type instead of the wrapper.
  @override
  ZorphyPatch<Sub> compose(ZorphyPatch<Sub> next) => patch.compose(
    next is PatchNested<Sub, ZorphyPatch<Sub>> ? next.patch : next,
  );

  /// Composes another carry of the same nested field, keeping THIS wrapper's
  /// static type parameters.
  ///
  /// A generated patch's `compose` narrows its result to the concrete nested
  /// patch, so the cast is safe for generated carries; preserving the type
  /// matters because generated `invert` narrows the carry back to
  /// `PatchNested<Sub, SubPatch>`.
  PatchNested<Sub, SubPatch> composeNested(
    covariant PatchNested<Sub, SubPatch> next,
  ) => PatchNested<Sub, SubPatch>(patch.compose(next.patch) as SubPatch);

  @override
  ZorphyPatch<Sub> invert(Sub before) => patch.invert(before);

  /// The inverse as a nested patch of the same shape.
  ///
  /// The inner patch narrows its own `invert` covariantly (a generated
  /// `<Sub>Patch` returns a `<Sub>Patch`), but [PatchNested] cannot require
  /// that of an arbitrary [SubPatch], so the inverse is carried as a
  /// [ZorphyPatch] of [Sub]. It stays a [PatchNested] — and therefore still
  /// resolves through the legacy [Patch] arm — whatever the inner patch
  /// returns.
  PatchNested<Sub, ZorphyPatch<Sub>> invertNested(Sub before) =>
      PatchNested<Sub, ZorphyPatch<Sub>>(patch.invert(before));

  @override
  Map<String, Object?> toWire() => patch.toWire();

  @override
  Set<String> get changedPaths => patch.changedPaths;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PatchNested<Sub, SubPatch> &&
          runtimeType == other.runtimeType &&
          other.patch == patch;

  @override
  int get hashCode => patch.hashCode;

  @override
  String toString() => 'PatchNested<$Sub, $SubPatch>($patch)';
}

/// One operation on a list field of a patch.
///
/// Sealed, so a `switch` over it is exhaustive. A list is edited
/// operationally rather than by whole-value assignment so a burst of small
/// edits stays cheap and readable on the wire.
///
/// Every variant returns a fresh list; [apply] never mutates its target.
sealed class ListPatchOp<E> {
  const ListPatchOp();

  /// Replaces the whole list with [items].
  const factory ListPatchOp.replaceAll(List<E> items) = ListReplaceAll<E>;

  /// Appends [item] at the end.
  const factory ListPatchOp.append(E item) = ListAppend<E>;

  /// Removes the item at [index], as a [RangeError] when it is out of range.
  const factory ListPatchOp.removeAt(int index) = ListRemoveAt<E>;

  /// Replaces the item at [index], as a [RangeError] when it is out of range.
  const factory ListPatchOp.updateAt(int index, E item) = ListUpdateAt<E>;

  /// Replaces the element at [index] with [value], appending it when the index
  /// is past the end — the element-level edit a keyed collection diff emits.
  const factory ListPatchOp.upsert(int index, E value, {Object? key}) =
      ListUpsert<E>;

  /// Removes the element at [index], as a [RangeError] when it is out of
  /// range — the element-level removal a keyed collection diff emits.
  const factory ListPatchOp.remove(int index, {Object? key}) = ListRemove<E>;

  /// Applies this operation to [target] and returns the resulting list.
  ///
  /// [target] is never mutated.
  List<E> apply(List<E> target);
}

/// Replaces the whole list. [items] is held as given — a `const` op cannot copy
/// it — so a caller that keeps mutating the list it passed in would see the
/// change.
final class ListReplaceAll<E> extends ListPatchOp<E> {
  const ListReplaceAll(this.items);

  final List<E> items;

  @override
  List<E> apply(List<E> _) => List<E>.of(items);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListReplaceAll<E> &&
          runtimeType == other.runtimeType &&
          _listEquality.equals(other.items, items);

  @override
  int get hashCode => Object.hashAll(items);

  @override
  String toString() => 'ListPatchOp<$E>.replaceAll($items)';
}

/// Appends one item.
final class ListAppend<E> extends ListPatchOp<E> {
  const ListAppend(this.item);

  final E item;

  @override
  List<E> apply(List<E> target) => <E>[...target, item];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListAppend<E> &&
          runtimeType == other.runtimeType &&
          other.item == item;

  @override
  int get hashCode => item.hashCode;

  @override
  String toString() => 'ListPatchOp<$E>.append($item)';
}

/// Removes the item at [index].
final class ListRemoveAt<E> extends ListPatchOp<E> {
  const ListRemoveAt(this.index);

  final int index;

  @override
  List<E> apply(List<E> target) => List<E>.of(target)..removeAt(index);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListRemoveAt<E> &&
          runtimeType == other.runtimeType &&
          other.index == index;

  @override
  int get hashCode => index.hashCode;

  @override
  String toString() => 'ListPatchOp<$E>.removeAt($index)';
}

/// Replaces the item at [index].
final class ListUpdateAt<E> extends ListPatchOp<E> {
  const ListUpdateAt(this.index, this.item);

  final int index;
  final E item;

  @override
  List<E> apply(List<E> target) => List<E>.of(target)..[index] = item;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListUpdateAt<E> &&
          runtimeType == other.runtimeType &&
          other.index == index &&
          other.item == item;

  @override
  int get hashCode => Object.hash(index, item);

  @override
  String toString() => 'ListPatchOp<$E>.updateAt($index, $item)';
}

/// Replaces the element at [index] with [value], appending it when [index] is
/// past the end.
///
/// [key] is the element's principal key (or, for a value collection, the value
/// itself). It is transport metadata, not a lookup: an element-level delta is
/// positional on the wire — the receiver folds it over the list it already
/// holds — while [key] is what names the element in a [changedPaths] pointer,
/// so a conflict is reported as `/offers/offer-42` instead of a position that
/// a previous removal may have shifted (#846).
final class ListUpsert<E> extends ListPatchOp<E> {
  const ListUpsert(this.index, this.value, {this.key});

  /// The position in the resulting list.
  final int index;

  /// The element this operation installs.
  final E value;

  /// The element's principal key, or `null` for an unkeyed collection.
  final Object? key;

  @override
  List<E> apply(List<E> target) {
    final result = List<E>.of(target);
    if (index < result.length) {
      result[index] = value;
    } else {
      result.add(value);
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListUpsert<E> &&
          runtimeType == other.runtimeType &&
          other.index == index &&
          other.key == key &&
          other.value == value;

  @override
  int get hashCode => Object.hash(index, key, value);

  @override
  String toString() => 'ListPatchOp<$E>.upsert($index, $key, $value)';
}

/// Removes the element at [index], as a [RangeError] when it is out of range.
///
/// [key] carries the same role it has on [ListUpsert]: it names the element in
/// a [changedPaths] pointer, so the wire form of a removal is
/// `{op: remove, index, key}`.
final class ListRemove<E> extends ListPatchOp<E> {
  const ListRemove(this.index, {this.key});

  /// The position in the list this operation applies to.
  final int index;

  /// The element's principal key, or `null` for an unkeyed collection.
  final Object? key;

  @override
  List<E> apply(List<E> target) => List<E>.of(target)..removeAt(index);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListRemove<E> &&
          runtimeType == other.runtimeType &&
          other.index == index &&
          other.key == key;

  @override
  int get hashCode => Object.hash(index, key);

  @override
  String toString() => 'ListPatchOp<$E>.remove($index, $key)';
}

/// One operation on a map field of a patch — the key-keyed counterpart of
/// [ListPatchOp].
///
/// Sealed, so a `switch` over it is exhaustive. A map is edited by key rather
/// than by whole-value assignment for the same reason a list is edited
/// operationally: a burst of small edits stays cheap and readable on the wire.
///
/// [MapPut] is also the update: setting a key that already exists overwrites
/// it, so no separate update variant is needed.
///
/// Every variant returns a fresh map; [apply] never mutates its target.
sealed class MapPatchOp<K, V> {
  const MapPatchOp();

  /// Replaces the whole map with [entries].
  const factory MapPatchOp.replaceAll(Map<K, V> entries) = MapReplaceAll<K, V>;

  /// Sets [key] to [value], inserting it when absent and overwriting it when
  /// present.
  const factory MapPatchOp.put(K key, V value) = MapPut<K, V>;

  /// Removes [key], and is a no-op when the key is absent.
  const factory MapPatchOp.remove(K key) = MapRemove<K, V>;

  /// Applies this operation to [target] and returns the resulting map.
  ///
  /// [target] is never mutated.
  Map<K, V> apply(Map<K, V> target);
}

/// Replaces the whole map. [entries] is held as given — a `const` op cannot
/// copy it — so a caller that keeps mutating the map it passed in would see the
/// change.
final class MapReplaceAll<K, V> extends MapPatchOp<K, V> {
  const MapReplaceAll(this.entries);

  final Map<K, V> entries;

  @override
  Map<K, V> apply(Map<K, V> _) => Map<K, V>.of(entries);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapReplaceAll<K, V> &&
          runtimeType == other.runtimeType &&
          _mapEquality.equals(other.entries, entries);

  @override
  int get hashCode => _mapEquality.hash(entries);

  @override
  String toString() => 'MapPatchOp<$K, $V>.replaceAll($entries)';
}

/// Sets one key.
final class MapPut<K, V> extends MapPatchOp<K, V> {
  const MapPut(this.key, this.value);

  final K key;
  final V value;

  @override
  Map<K, V> apply(Map<K, V> target) => Map<K, V>.of(target)..[key] = value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapPut<K, V> &&
          runtimeType == other.runtimeType &&
          other.key == key &&
          other.value == value;

  @override
  int get hashCode => Object.hash(key, value);

  @override
  String toString() => 'MapPatchOp<$K, $V>.put($key, $value)';
}

/// Removes one key.
final class MapRemove<K, V> extends MapPatchOp<K, V> {
  const MapRemove(this.key);

  final K key;

  @override
  Map<K, V> apply(Map<K, V> target) => Map<K, V>.of(target)..remove(key);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapRemove<K, V> &&
          runtimeType == other.runtimeType &&
          other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => 'MapPatchOp<$K, $V>.remove($key)';
}

/// An ordered sequence of [ListPatchOp] steps — the collection-delta half of
/// the patch algebra (ISSUE-008).
///
/// A list field is patched operationally rather than by whole-value
/// assignment, so a burst of small edits stays cheap and readable on the wire.
/// The delta implements the same algebra the generated `<Name>Patch` classes
/// do, which makes it composable with them and — through the legacy [Patch]
/// surface — applicable by a generated `patchWith` exactly like a patch.
///
/// ## Laws
///
/// - **Minimal diff.** [diff] carries no op for two content-equal lists, and an
///   append tail, a removal tail and an in-place edit each become the single
///   [ListPatchOp] that expresses them.
/// - **No mutation.** [apply] folds the ops in order and returns a fresh list.
/// - **Composition.** [compose] concatenates, so
///   `(a.compose(b)).apply(x) == b.apply(a.apply(x))`.
/// - **Invert round-trip.** `d.invert(x).apply(d.apply(x)) == x`.
///
/// [compose] concatenates positional steps, which is exact for a chain of
/// deltas along one lineage. Two deltas derived INDEPENDENTLY from the same
/// base are only guaranteed to merge while neither changes the list length:
/// the second delta's indices were computed against the base, not against the
/// first delta's result. A delta carrying a length-changing step reports the
/// collection pointer in [changedPaths], so the merge gate sees the conflict
/// (see [ListPatchDelta.changedPaths]).
final class ListPatchDelta<E> implements ZorphyPatch<List<E>>, Patch<List<E>> {
  /// Creates a delta over [ops], applied in order.
  const ListPatchDelta(this.ops);

  /// The empty delta: no operation, no change.
  ///
  /// Not `const`: a type variable may not appear in a const expression, and
  /// the canonical empty ops list is what makes this allocation-free anyway.
  ListPatchDelta.empty() : ops = const <ListPatchOp<Never>>[];

  /// The steps this delta applies, in order.
  final List<ListPatchOp<E>> ops;

  /// The smallest delta that turns [previous] into [next].
  ///
  /// Identical and content-equal lists carry no op. A changed tail is an
  /// append (per added item) or a removal (per removed item, from the end);
  /// a same-length list with changed positions is one updateAt per position.
  /// A structural change between unchanged neighbours falls back to a single
  /// replaceAll — the op vocabulary has no insertion, so nothing finer is
  /// expressible.
  ///
  /// A static member cannot see the class's type variables, so `diff` declares
  /// its own — the caller supplies them from the two lists it passes in. This
  /// matches the generic `<Name>Patch.diff` shape (ISSUE-007).
  static ListPatchDelta<E> diff<E>(List<E> previous, List<E> next) {
    // Type variables are never const-eligible, so the empty delta is built
    // rather than `const`; its `ops` list is the canonical const one.
    final empty = ListPatchDelta<E>.empty();
    if (identical(previous, next)) return empty;
    if (previous.length == next.length &&
        _listEquality.equals(previous, next)) {
      return empty;
    }

    final shortest = previous.length < next.length
        ? previous.length
        : next.length;
    var prefix = 0;
    while (prefix < shortest && previous[prefix] == next[prefix]) {
      prefix++;
    }

    // Pure append: every previous item survives at the same position.
    if (prefix == previous.length && next.length > previous.length) {
      return ListPatchDelta<E>(<ListPatchOp<E>>[
        for (var i = prefix; i < next.length; i++)
          ListPatchOp<E>.append(next[i]),
      ]);
    }

    // Pure removal of the tail: drop from the end so every index stays valid.
    if (prefix == next.length && previous.length > next.length) {
      return ListPatchDelta<E>(<ListPatchOp<E>>[
        for (var i = previous.length - 1; i >= next.length; i--)
          ListPatchOp<E>.removeAt(i),
      ]);
    }

    // Same shape: a positional edit per changed position.
    if (previous.length == next.length) {
      final ops = <ListPatchOp<E>>[];
      for (var i = 0; i < next.length; i++) {
        if (previous[i] != next[i])
          ops.add(ListPatchOp<E>.updateAt(i, next[i]));
      }
      return ops.isEmpty ? empty : ListPatchDelta<E>(ops);
    }

    return ListPatchDelta<E>(<ListPatchOp<E>>[
      ListPatchOp<E>.replaceAll(List<E>.of(next)),
    ]);
  }

  /// The smallest ELEMENT-level delta that turns [previous] into [next].
  ///
  /// [keyOf] reads an element's principal key. Because every element is
  /// addressed by its key rather than its position:
  ///
  /// * one changed element is one [ListUpsert] — a listing refresh where a
  ///   single price moved no longer re-sends the whole catalogue, and
  /// * a removal in the middle of a long list is one [ListRemove] — the
  ///   positional [diff] cannot express it, so it falls back to a
  ///   [ListReplaceAll] and re-sends every surviving element.
  ///
  /// Ops are ordered so [apply] folds them in one pass: removals first, from
  /// the end of [previous] backwards (so each remaining index stays valid),
  /// then one upsert per element that is new, at a different position, or
  /// content-changed. The vocabulary has no move step, so a reordering costs
  /// one upsert per moved element.
  ///
  /// Keys must be unique within a list; behaviour with a duplicate key is
  /// unspecified.
  static ListPatchDelta<E> diffKeyed<E>(
    List<E> previous,
    List<E> next, {
    required Object? Function(E element) keyOf,
  }) {
    final empty = ListPatchDelta<E>.empty();
    if (identical(previous, next)) return empty;

    final nextKeys = <Object?>{for (final element in next) keyOf(element)};
    final removed = <Object?>{
      for (final element in previous)
        if (!nextKeys.contains(keyOf(element))) keyOf(element),
    };

    final ops = <ListPatchOp<E>>[];
    for (var i = previous.length - 1; i >= 0; i--) {
      final key = keyOf(previous[i]);
      if (removed.contains(key)) ops.add(ListPatchOp<E>.remove(i, key: key));
    }

    // The list the removals leave behind: an element that did not move relative
    // to it is unchanged, whatever its index was in `previous`.
    final surviving = <E>[
      for (final element in previous)
        if (!removed.contains(keyOf(element))) element,
    ];
    final survivingIndex = <Object?, int>{
      for (var i = 0; i < surviving.length; i++) keyOf(surviving[i]): i,
    };
    for (var i = 0; i < next.length; i++) {
      final element = next[i];
      final key = keyOf(element);
      final at = survivingIndex[key];
      if (at == null || at != i || surviving[at] != element) {
        ops.add(ListPatchOp<E>.upsert(i, element, key: key));
      }
    }
    return ops.isEmpty ? empty : ListPatchDelta<E>(ops);
  }

  /// A delta over the same steps with every carried element transformed by
  /// [transform].
  ///
  /// Positions, keys and step kinds are preserved, so a wire encoder can map
  /// each element to its wire spelling and still emit the same delta shape
  /// (#1001).
  ListPatchDelta<F> mapElements<F>(F Function(E element) transform) =>
      ListPatchDelta<F>(<ListPatchOp<F>>[
        for (final op in ops)
          switch (op) {
            ListReplaceAll<E>(:final items) => ListPatchOp<F>.replaceAll(<F>[
              for (final item in items) transform(item),
            ]),
            ListAppend<E>(:final item) => ListPatchOp<F>.append(
              transform(item),
            ),
            ListRemoveAt<E>(:final index) => ListPatchOp<F>.removeAt(index),
            ListUpdateAt<E>(:final index, :final item) =>
              ListPatchOp<F>.updateAt(index, transform(item)),
            ListUpsert<E>(:final index, :final key, :final value) =>
              ListPatchOp<F>.upsert(index, transform(value), key: key),
            ListRemove<E>(:final index, :final key) => ListPatchOp<F>.remove(
              index,
              key: key,
            ),
          },
      ]);

  @override
  bool get isEmpty => ops.isEmpty;

  @override
  bool get isNotEmpty => ops.isNotEmpty;

  /// The element-level pointers this delta touches, relative to the list it
  /// applies to.
  ///
  /// An element operation contributes `/<key>` — the principal key it carries,
  /// or its index for an unkeyed one, escaped as one RFC 6901 token (#846) —
  /// so two deltas that touch different elements report disjoint paths and
  /// compose without a conflict.
  ///
  /// An operation that can move OTHER elements contributes the empty pointer:
  /// the list itself, which then subsumes every element path beneath it.
  /// That is [ListReplaceAll] and [ListAppend] (whose tail position is only
  /// known against a base), and [ListRemove]/[ListRemoveAt], because a
  /// removal shifts every later position while [compose] concatenates the
  /// positional steps of both deltas. A [ListUpsert] names its element, but it
  /// appends when its index is past the end, so two deltas derived from the
  /// same base are only guaranteed to merge while neither changes the list
  /// length; an appending upsert is positional at the tail.
  ///
  /// Part of the [ZorphyPatch] contract, so a patch that carries this delta
  /// reports the element paths instead of the collection root.
  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    for (final op in ops) {
      switch (op) {
        case ListReplaceAll<E>() ||
            ListAppend<E>() ||
            ListRemove<E>() ||
            ListRemoveAt<E>():
          return const <String>{''};
        case ListUpsert<E>(:final index, :final key):
          paths.add(_elementPointer(index, key));
        case ListUpdateAt<E>(:final index):
          paths.add('/$index');
      }
    }
    return paths;
  }

  @override
  List<E> apply(List<E> target) {
    if (isEmpty) return target;
    var result = target;
    for (final op in ops) {
      result = op.apply(result);
    }
    return result;
  }

  /// The legacy [Patch] entry point: same behaviour as [apply].
  @override
  List<E> applyTo(List<E> entity) => apply(entity);

  @override
  ListPatchDelta<E> compose(covariant ListPatchDelta<E> next) {
    if (next.isEmpty) return this;
    if (isEmpty) return next;
    return ListPatchDelta<E>(<ListPatchOp<E>>[...ops, ...next.ops]);
  }

  /// The delta that restores [before].
  ///
  /// The ops are positional, so a positional inverse would have to replay
  /// intermediate list states this delta does not carry. Restoring the prior
  /// list wholesale is the one shape that is correct for every composition,
  /// which is why the inverse is a single replaceAll rather than the mirror of
  /// each step.
  @override
  ListPatchDelta<E> invert(List<E> before) {
    if (isEmpty) return ListPatchDelta<E>.empty();
    return ListPatchDelta<E>(<ListPatchOp<E>>[
      ListPatchOp<E>.replaceAll(List<E>.of(before)),
    ]);
  }

  @override
  Map<String, Object?> toWire() => <String, Object?>{
    'ops': <Object?>[
      for (final op in ops)
        switch (op) {
          ListReplaceAll<E>(:final items) => <String, Object?>{
            'op': 'replaceAll',
            'items': items,
          },
          ListAppend<E>(:final item) => <String, Object?>{
            'op': 'append',
            'item': item,
          },
          ListRemoveAt<E>(:final index) => <String, Object?>{
            'op': 'removeAt',
            'index': index,
          },
          ListUpdateAt<E>(:final index, :final item) => <String, Object?>{
            'op': 'updateAt',
            'index': index,
            'item': item,
          },
          ListUpsert<E>(:final index, :final key, :final value) =>
            <String, Object?>{
              'op': 'upsert',
              'index': index,
              'key': key,
              'value': value,
            },
          ListRemove<E>(:final index, :final key) => <String, Object?>{
            'op': 'remove',
            'index': index,
            'key': key,
          },
        },
    ],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListPatchDelta<E> && _listEquality.equals(other.ops, ops);

  @override
  int get hashCode => Object.hashAll(ops);

  @override
  String toString() => 'ListPatchDelta<$E>($ops)';
}

/// An ordered sequence of [MapPatchOp] steps — the key-keyed counterpart of
/// [ListPatchDelta].
///
/// Same algebra and the same laws: [diff] is minimal (one put per added or
/// changed key, one remove per dropped key, none for an unchanged map),
/// [apply] never mutates, [compose] concatenates and [invert] round-trips.
final class MapPatchDelta<K, V>
    implements ZorphyPatch<Map<K, V>>, Patch<Map<K, V>> {
  /// Creates a delta over [ops], applied in order.
  const MapPatchDelta(this.ops);

  /// The empty delta: no operation, no change.
  ///
  /// Not `const`, for the same reason as [ListPatchDelta.empty].
  MapPatchDelta.empty() : ops = const <MapPatchOp<Never, Never>>[];

  /// The steps this delta applies, in order.
  final List<MapPatchOp<K, V>> ops;

  /// The smallest delta that turns [previous] into [next].
  ///
  /// Puts are emitted in [next]'s key order and removals in [previous]'s, so
  /// the same pair always yields the same delta.
  /// As in [ListPatchDelta.diff], the static declares its own type parameters.
  static MapPatchDelta<K, V> diff<K, V>(Map<K, V> previous, Map<K, V> next) {
    final empty = MapPatchDelta<K, V>.empty();
    if (identical(previous, next)) return empty;
    final ops = <MapPatchOp<K, V>>[];
    for (final entry in next.entries) {
      if (!previous.containsKey(entry.key) ||
          previous[entry.key] != entry.value) {
        ops.add(MapPatchOp<K, V>.put(entry.key, entry.value));
      }
    }
    for (final key in previous.keys) {
      if (!next.containsKey(key)) ops.add(MapPatchOp<K, V>.remove(key));
    }
    return ops.isEmpty ? empty : MapPatchDelta<K, V>(ops);
  }

  /// A delta over the same steps with every key and value transformed by the
  /// given functions.
  ///
  /// Step kinds are preserved, so a wire encoder can map a key and a value to
  /// their wire spelling and still emit the same delta shape (#1001).
  MapPatchDelta<K2, V2> mapEntries<K2, V2>({
    required K2 Function(K key) key,
    required V2 Function(V value) value,
  }) => MapPatchDelta<K2, V2>(<MapPatchOp<K2, V2>>[
    for (final op in ops)
      switch (op) {
        MapReplaceAll<K, V>(:final entries) => MapPatchOp<K2, V2>.replaceAll(
          <K2, V2>{
            for (final entry in entries.entries)
              key(entry.key): value(entry.value),
          },
        ),
        MapPut<K, V>(key: final k, value: final v) => MapPatchOp<K2, V2>.put(
          key(k),
          value(v),
        ),
        MapRemove<K, V>(key: final k) => MapPatchOp<K2, V2>.remove(key(k)),
      },
  ]);

  @override
  bool get isEmpty => ops.isEmpty;

  @override
  bool get isNotEmpty => ops.isNotEmpty;

  /// The entry-level pointers this delta touches, relative to the map it
  /// applies to.
  ///
  /// A keyed edit contributes `/<key>` — the entry it puts or removes,
  /// escaped as one RFC 6901 token so a key containing `~` or `/` stays one
  /// segment (#846) — so two deltas that touch different entries compose
  /// without a conflict. A [MapReplaceAll] contributes the empty pointer: the
  /// map itself, which then subsumes every entry path beneath it.
  ///
  /// As on [ListPatchDelta], part of the [ZorphyPatch] contract.
  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    for (final op in ops) {
      switch (op) {
        case MapReplaceAll<K, V>():
          return const <String>{''};
        case MapPut<K, V>(:final key) || MapRemove<K, V>(:final key):
          paths.add('/${_pointerToken(key)}');
      }
    }
    return paths;
  }

  @override
  Map<K, V> apply(Map<K, V> target) {
    if (isEmpty) return target;
    var result = target;
    for (final op in ops) {
      result = op.apply(result);
    }
    return result;
  }

  /// The legacy [Patch] entry point: same behaviour as [apply].
  @override
  Map<K, V> applyTo(Map<K, V> entity) => apply(entity);

  @override
  MapPatchDelta<K, V> compose(covariant MapPatchDelta<K, V> next) {
    if (next.isEmpty) return this;
    if (isEmpty) return next;
    return MapPatchDelta<K, V>(<MapPatchOp<K, V>>[...ops, ...next.ops]);
  }

  /// The delta that restores [before] — a single replaceAll, for the same
  /// reason [ListPatchDelta.invert] is: positional history is not carried.
  @override
  MapPatchDelta<K, V> invert(Map<K, V> before) {
    if (isEmpty) return MapPatchDelta<K, V>.empty();
    return MapPatchDelta<K, V>(<MapPatchOp<K, V>>[
      MapPatchOp<K, V>.replaceAll(Map<K, V>.of(before)),
    ]);
  }

  @override
  Map<String, Object?> toWire() => <String, Object?>{
    'ops': <Object?>[
      for (final op in ops)
        switch (op) {
          MapReplaceAll<K, V>(:final entries) => <String, Object?>{
            'op': 'replaceAll',
            'entries': entries,
          },
          MapPut<K, V>(:final key, :final value) => <String, Object?>{
            'op': 'put',
            'key': key,
            'value': value,
          },
          MapRemove<K, V>(:final key) => <String, Object?>{
            'op': 'remove',
            'key': key,
          },
        },
    ],
  };

  /// The field-level wire form: a bare list of steps, not `{'ops': [...]}`.
  ///
  /// A replacement map may legitimately contain a literal `ops` key, so a
  /// wrapper keyed `ops` would make the two shapes ambiguous (#215). A map
  /// field therefore carries the bare list; `ZorphyPatchWire.mapDelta` reads a
  /// list as steps and a map as a replacement.
  List<Object?> toWireSteps() => <Object?>[
    for (final op in ops)
      switch (op) {
        MapReplaceAll<K, V>(:final entries) => <String, Object?>{
          'op': 'replaceAll',
          'entries': entries,
        },
        MapPut<K, V>(:final key, :final value) => <String, Object?>{
          'op': 'put',
          'key': key,
          'value': value,
        },
        MapRemove<K, V>(:final key) => <String, Object?>{
          'op': 'remove',
          'key': key,
        },
      },
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapPatchDelta<K, V> && _listEquality.equals(other.ops, ops);

  @override
  int get hashCode => Object.hashAll(ops);

  @override
  String toString() => 'MapPatchDelta<$K, $V>($ops)';
}

/// The [`changedPaths`] pointer of one list element: its principal key when it
/// carries one, its index otherwise.
///
/// A keyed element is named by what identifies it rather than by where it sits,
/// so `/offers/offer-42` survives a preceding removal that would shift position
/// 42 (#846).
String _elementPointer(int index, Object? key) =>
    key == null ? '/$index' : '/${_pointerToken(key)}';

/// Escapes [key] as one RFC 6901 JSON Pointer token: `~` becomes `~0`, then
/// `/` becomes `~1`.
///
/// Without it the map key `a/b` renders `/a/b`, which [_conflictPath] reads as
/// an edit beneath `/a`, and the distinct keys `a/b` and `a~1b` collapse onto
/// the same pointer. `patch_wire.dart` centralizes the same transform in
/// `ZorphyPatchWire.pointerToken`, but the dependency runs the other way, so
/// the two-line escape is restated here (#846).
String _pointerToken(Object? key) =>
    key.toString().replaceAll('~', '~0').replaceAll('/', '~1');
