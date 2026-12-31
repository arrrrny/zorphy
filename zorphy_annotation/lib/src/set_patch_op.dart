/// Operational edits on a set field: [SetPatchOp] and its variants.

part of 'patch.dart';

/// One operation on a set field of a patch.
///
/// Sealed, so a `switch` over it is exhaustive. A set is edited by element
/// rather than by whole-value assignment for the same reason a list is: a
/// burst of small edits stays cheap and readable on the wire. A set has no
/// positions and no separate key — the element IS its identity — so [add] and
/// [remove] address the element directly and there is no update variant (a
/// set element's "update" is a remove followed by an add, or a [replaceAll]).
///
/// Every variant returns a fresh set; [apply] never mutates its target.
sealed class SetPatchOp<E> {
  const SetPatchOp();

  /// Replaces the whole set with [values].
  const factory SetPatchOp.replaceAll(Set<E> values) = SetReplaceAll<E>;

  /// Inserts [value]; a no-op when the set already holds it.
  const factory SetPatchOp.add(E value) = SetAdd<E>;

  /// Removes [value], and is a no-op when the set does not hold it.
  const factory SetPatchOp.remove(E value) = SetRemove<E>;

  /// Applies this operation to [target] and returns the resulting set.
  ///
  /// [target] is never mutated.
  Set<E> apply(Set<E> target);
}

/// Replaces the whole set. [values] is held as given — a `const` op cannot copy
/// it — so a caller that keeps mutating the set it passed in would see the
/// change.
final class SetReplaceAll<E> extends SetPatchOp<E> {
  const SetReplaceAll(this.values);

  final Set<E> values;

  @override
  Set<E> apply(Set<E> _) => <E>{...values};

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SetReplaceAll<E> || runtimeType != other.runtimeType) {
      return false;
    }
    // O(N) order-insensitive membership (#1591): a length fast-path, then one
    // hash-membership pass per element. `==`/`hashCode` are the elements' own,
    // exactly as the linear scan used them, so a set of nested collections
    // still compares by that same membership (#1462). `remove` reports false
    // when an element has no distinct counterpart left, so a skipped removal
    // stays observable and a length mismatch is a fast no. The runtimeType
    // guard keeps two different SetReplaceAll specializations from comparing
    // equal (#1562), as SetAdd/SetRemove already do.
    if (values.length != other.values.length) return false;
    final remaining = <E>{...other.values};
    for (final element in values) {
      if (!remaining.remove(element)) return false;
    }
    return true;
  }

  @override
  int get hashCode => ZorphyCollections.hash(values);

  @override
  String toString() => 'SetPatchOp<$E>.replaceAll($values)';
}

/// Inserts one element.
final class SetAdd<E> extends SetPatchOp<E> {
  const SetAdd(this.value);

  final E value;

  @override
  Set<E> apply(Set<E> target) => <E>{...target, value};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SetAdd<E> &&
          runtimeType == other.runtimeType &&
          ZorphyCollections.equals(other.value, value);

  @override
  int get hashCode => ZorphyCollections.hash(value);

  @override
  String toString() => 'SetPatchOp<$E>.add($value)';
}

/// Removes one element; a no-op when the set does not hold it.
final class SetRemove<E> extends SetPatchOp<E> {
  const SetRemove(this.value);

  final E value;

  @override
  Set<E> apply(Set<E> target) => <E>{...target}..remove(value);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SetRemove<E> &&
          runtimeType == other.runtimeType &&
          ZorphyCollections.equals(other.value, value);

  @override
  int get hashCode => ZorphyCollections.hash(value);

  @override
  String toString() => 'SetPatchOp<$E>.remove($value)';
}
