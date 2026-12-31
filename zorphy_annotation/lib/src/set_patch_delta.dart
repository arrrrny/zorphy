/// The collection-delta half of the patch algebra for sets:
/// [SetPatchDelta].

part of 'patch.dart';

/// An ordered sequence of [SetPatchOp] steps — the element-keyed counterpart of
/// [ListPatchDelta] and [MapPatchDelta].
///
/// A set has no positions and no separate key: the element IS its identity, so
/// an element-level delta is a sequence of `add`/`remove` steps plus the
/// whole-set `replaceAll`, exactly like a map delta keyed by its entries. The
/// delta implements the same algebra the generated `<Name>Patch` classes do,
/// which makes it composable with them and — through the [ZorphyPatch] surface —
/// applicable by a generated `patchWith` exactly like a patch.
///
/// ## Laws
///
/// - **Minimal diff.** [diff] carries no op for two equal sets, one `add` per
///   element only in `next`, one `remove` per element only in `previous`.
/// - **No mutation.** [apply] folds the ops in order and returns a fresh set.
/// - **Composition.** [compose] concatenates, so
///   `(a.compose(b)).apply(x) == b.apply(a.apply(x))`.
/// - **Invert round-trip.** `d.invert(x).apply(d.apply(x)) == x`.
///
/// [compose] concatenates steps, which is exact for a chain of deltas along one
/// lineage. Two deltas derived INDEPENDENTLY from the same base are guaranteed
/// to merge while their step sets are disjoint; a shared element edited by both
/// is order-dependent, so the merge gate treats a shared element as a
/// potential conflict via [changedPaths] (the element pointer appears on both
/// sides, which [ZorphyPatch.conflictingPaths] reports).
final class SetPatchDelta<E> implements ZorphyPatch<Set<E>> {
  /// Creates a delta over [ops], applied in order.
  const SetPatchDelta(this.ops);

  /// The empty delta: no operation, no change.
  ///
  /// Not `const`: a type variable may not appear in a const expression, and the
  /// canonical empty ops list is what makes this allocation-free anyway.
  SetPatchDelta.empty() : ops = const <SetPatchOp<Never>>[];

  /// The steps this delta applies, in order.
  final List<SetPatchOp<E>> ops;

  /// The smallest delta that turns [previous] into [next].
  ///
  /// Removals are emitted first, from an arbitrary order (a set has no order),
  /// then additions. Applying the list in that order is exact: the removals
  /// free the elements the additions may re-add, and the result is [next]
  /// regardless of the relative order of independent steps.
  static SetPatchDelta<E> diff<E>(Set<E> previous, Set<E> next) {
    final empty = SetPatchDelta<E>.empty();
    if (identical(previous, next)) return empty;
    final toRemove = <E>{
      for (final element in previous)
        if (!next.contains(element)) element,
    };
    final toAdd = <E>{
      for (final element in next)
        if (!previous.contains(element)) element,
    };
    if (toRemove.isEmpty && toAdd.isEmpty) return empty;
    return SetPatchDelta<E>(<SetPatchOp<E>>[
      for (final element in toRemove) SetPatchOp<E>.remove(element),
      for (final element in toAdd) SetPatchOp<E>.add(element),
    ]);
  }

  /// A delta over the same steps with every carried element transformed by
  /// [transform].
  ///
  /// Step kinds are preserved, so a wire encoder can map each element to its
  /// wire spelling and still emit the same delta shape (#1001).
  SetPatchDelta<F> mapElements<F>(F Function(E element) transform) =>
      SetPatchDelta<F>(<SetPatchOp<F>>[
        for (final op in ops)
          switch (op) {
            SetReplaceAll<E>(:final values) => SetPatchOp<F>.replaceAll(<F>{
              for (final element in values) transform(element),
            }),
            SetAdd<E>(:final value) => SetPatchOp<F>.add(transform(value)),
            SetRemove<E>(:final value) => SetPatchOp<F>.remove(
              transform(value),
            ),
          },
      ]);

  @override
  bool get isEmpty => ops.isEmpty;

  @override
  bool get isNotEmpty => ops.isNotEmpty;

  /// The element-level pointers this delta touches, relative to the set it
  /// applies to.
  ///
  /// An `add`/`remove` contributes `/<element>` — the element as one RFC 6901
  /// token — so a delta touching one element reports that element and not the
  /// whole set, and two deltas that touch different elements report disjoint
  /// paths and compose without a conflict. A [SetReplaceAll] contributes the
  /// empty pointer: the set itself, which subsumes every element path beneath
  /// it. Part of the [ZorphyPatch] contract, so a patch carrying this delta
  /// reports the element paths instead of the set root.
  @override
  Set<String> get changedPaths {
    final paths = <String>{};
    for (final op in ops) {
      switch (op) {
        case SetReplaceAll<E>():
          return const <String>{''};
        case SetAdd<E>(:final value) || SetRemove<E>(:final value):
          paths.add('/${zorphyPointerToken(value)}');
      }
    }
    return paths;
  }

  @override
  Set<E> apply(Set<E> target) {
    if (isEmpty) return target;
    // One mutable working copy for the whole delta: K ops fold into it instead
    // of allocating K intermediate sets (#1591).
    final working = <E>{...target};
    for (final op in ops) {
      switch (op) {
        case SetReplaceAll<E>(:final values):
          working
            ..clear()
            ..addAll(values);
        case SetAdd<E>(:final value):
          working.add(value);
        case SetRemove<E>(:final value):
          working.remove(value);
      }
    }
    return working;
  }

  @override
  SetPatchDelta<E> compose(covariant SetPatchDelta<E> next) {
    if (next.isEmpty) return this;
    if (isEmpty) return next;
    return SetPatchDelta<E>(<SetPatchOp<E>>[...ops, ...next.ops]);
  }

  /// The delta that restores [before] — a single replaceAll, for the same
  /// reason [ListPatchDelta.invert] and [MapPatchDelta.invert] are: positional
  /// history is not carried, and a wholesale restore is correct for every
  /// composition.
  @override
  SetPatchDelta<E> invert(Set<E> before) {
    if (isEmpty) return SetPatchDelta<E>.empty();
    return SetPatchDelta<E>(<SetPatchOp<E>>[
      SetPatchOp<E>.replaceAll(<E>{...before}),
    ]);
  }

  /// The field-level wire form: `{'ops': [...]}`, the shape
  /// [ZorphyPatchWire.setDelta] reads back.
  ///
  /// The elements are held as given; the generated `toWire` maps each to its
  /// wire spelling through [mapElements] before calling this, exactly like
  /// [ListPatchDelta] and [MapPatchDelta].
  @override
  Map<String, Object?> toWire() => <String, Object?>{
    'ops': <Object?>[for (final op in ops) _opToWire(op)],
  };

  /// The bare step list, not wrapped in `{'ops': [...]}`.
  ///
  /// A set field's whole-value form is a JSON array on the wire, so a set delta
  /// must be unambiguous against it; the wrapped `{'ops': [...]}` envelope of
  /// [toWire] is that unambiguous form, and [toWireSteps] exposes the bare
  /// steps for callers that already know the shape.
  List<Object?> toWireSteps() => <Object?>[for (final op in ops) _opToWire(op)];

  static Map<String, Object?> _opToWire(SetPatchOp<Object?> op) => switch (op) {
    SetReplaceAll<Object?>(:final values) => <String, Object?>{
      'op': 'replaceAll',
      'values': values,
    },
    SetAdd<Object?>(:final value) => <String, Object?>{
      'op': 'add',
      'value': value,
    },
    SetRemove<Object?>(:final value) => <String, Object?>{
      'op': 'remove',
      'value': value,
    },
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SetPatchDelta<E>) return false;
    if (other.ops.length != ops.length) return false;
    for (var i = 0; i < ops.length; i++) {
      if (ops[i] != other.ops[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => ZorphyCollections.hash(ops);

  @override
  String toString() => 'SetPatchDelta<$E>($ops)';
}
