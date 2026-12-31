/// The collection-delta half of the patch algebra for lists:
/// [ListPatchDelta].

part of 'patch.dart';

/// An ordered sequence of [ListPatchOp] steps — the collection-delta half of
/// the patch algebra (ISSUE-008).
///
/// A list field is patched operationally rather than by whole-value
/// assignment, so a burst of small edits stays cheap and readable on the wire.
/// The delta implements the same algebra the generated `<Name>Patch` classes
/// do, which makes it composable with them and — through the [ZorphyPatch]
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
final class ListPatchDelta<E> implements ZorphyPatch<List<E>> {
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

    // One scan of the common prefix (deep), computed once and reused. The old
    // code ran a separate full `_listEquality.equals` scan before this loop and
    // then re-scanned every position for the update ops; #1591 computes the
    // prefix once and starts the update loop after it, so each position is
    // compared at most once.
    final shortest = previous.length < next.length
        ? previous.length
        : next.length;
    var prefix = 0;
    while (prefix < shortest && _deepEquals(previous[prefix], next[prefix])) {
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

    // Same shape: a positional edit per changed position. The common prefix
    // [0, prefix) is equal, so the loop starts there and never re-scans it.
    if (previous.length == next.length) {
      final ops = <ListPatchOp<E>>[];
      for (var i = prefix; i < next.length; i++) {
        if (!_deepEquals(previous[i], next[i])) {
          ops.add(ListPatchOp<E>.updateAt(i, next[i]));
        }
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
  /// then one append or upsert per element that is new — a new element past
  /// the accumulated end appends, one in a slot or moved upserts — or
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
    // Ops fold over the accumulated list, which the removals shrink to
    // `surviving` and in-place upserts leave at that length; only appends
    // grow it. A NEW element past the accumulated end is a tail append and is
    // emitted as [ListAppend], not [ListUpsert]: an upsert there would report
    // an element path that a sibling append may have displaced, and composing
    // it would overwrite that append (#1437).
    var length = surviving.length;
    for (var i = 0; i < next.length; i++) {
      final element = next[i];
      final key = keyOf(element);
      final at = survivingIndex[key];
      if (at == null || at != i || !_deepEquals(surviving[at], element)) {
        if (at == null && i >= length) {
          ops.add(ListPatchOp<E>.append(element));
          length++;
        } else {
          ops.add(ListPatchOp<E>.upsert(i, element, key: key));
        }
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
  /// positional steps of both deltas. A [ListUpsert] names its element and is
  /// a positional replace-or-append, so a tail append must not travel as one:
  /// [diffKeyed] emits a new element past the accumulated end as [ListAppend]
  /// instead, so two concurrent appends report the collection root and
  /// composing them keeps both (#1437). A [ListUpsert] built by hand stays
  /// positional — it replaces in range and appends past the end — so it reports
  /// its element pointer and two hand-built appending upserts are the caller's
  /// to sequence, not this algebra's to merge.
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
    // One mutable working copy for the whole delta: K ops fold into it instead
    // of allocating K intermediate lists (#1591).
    final working = <E>[...target];
    for (final op in ops) {
      switch (op) {
        case ListReplaceAll<E>(:final items):
          working
            ..clear()
            ..addAll(items);
        case ListAppend<E>(:final item):
          working.add(item);
        case ListRemoveAt<E>(:final index):
          working.removeAt(index);
        case ListUpdateAt<E>(:final index, :final item):
          working[index] = item;
        case ListUpsert<E>(:final index, :final value):
          if (index < working.length) {
            working[index] = value;
          } else {
            working.add(value);
          }
        case ListRemove<E>(:final index):
          working.removeAt(index);
      }
    }
    return working;
  }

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
