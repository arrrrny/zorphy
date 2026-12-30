/// Operational edits on a list field: [ListPatchOp] and its variants.

part of 'patch.dart';

/// The element to feed [Object.hash] for an op carrying [value].
///
/// Collections are deep-hashed so the op hash matches the deep `==` (#1563).
/// Scalars are passed through unchanged: [Object.hash] re-hashes every `int`
/// argument, so feeding it `ZorphyCollections.hash(value)` — which equals
/// `value.hashCode` for a scalar — would double-hash and move the scalar hash
/// off the established `Object.hash(index, key, value)` composition.
Object? _hashableElement(Object? value) =>
    value is List || value is Map || value is Set
    ? ZorphyCollections.hash(value)
    : value;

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
  int get hashCode => _listEquality.hash(items);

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
          ZorphyCollections.equals(other.item, item);

  @override
  int get hashCode => ZorphyCollections.hash(item);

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
          ZorphyCollections.equals(other.item, item);

  @override
  int get hashCode => Object.hash(index, _hashableElement(item));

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
          ZorphyCollections.equals(other.value, value);

  @override
  int get hashCode => Object.hash(index, key, _hashableElement(value));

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
