/// The collection-delta half of the patch algebra for maps:
/// [MapPatchDelta], plus the JSON-pointer helpers both deltas share.

part of 'patch.dart';

/// An ordered sequence of [MapPatchOp] steps — the key-keyed counterpart of
/// [ListPatchDelta].
///
/// Same algebra and the same laws: [diff] is minimal (one put per added or
/// changed key, one remove per dropped key, none for an unchanged map),
/// [apply] never mutates, [compose] concatenates and [invert] round-trips.
final class MapPatchDelta<K, V> implements ZorphyPatch<Map<K, V>> {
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
          !_deepEquals(previous[entry.key], entry.value)) {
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
          paths.add('/${zorphyPointerToken(key)}');
      }
    }
    return paths;
  }

  @override
  Map<K, V> apply(Map<K, V> target) {
    if (isEmpty) return target;
    // One mutable working copy for the whole delta: K ops fold into it instead
    // of allocating K intermediate maps (#1591).
    final working = <K, V>{...target};
    for (final op in ops) {
      switch (op) {
        case MapReplaceAll<K, V>(:final entries):
          working
            ..clear()
            ..addEntries(entries.entries);
        case MapPut<K, V>(:final key, :final value):
          working[key] = value;
        case MapRemove<K, V>(:final key):
          working.remove(key);
      }
    }
    return working;
  }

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
  /// list as steps, a wrapped `{"ops": [...]}` envelope as its ops sequence
  /// (issue #1445), and any other map as a replacement.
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
    key == null ? '/$index' : '/${zorphyPointerToken(key)}';

/// Escapes [key] as one RFC 6901 JSON Pointer token: `~` becomes `~0`, then
/// `/` becomes `~1`.
///
/// Without it the map key `a/b` renders `/a/b`, which [_conflictPath] reads as
/// an edit beneath `/a`, and the distinct keys `a/b` and `a~1b` collapse onto
/// the same pointer. The transform is centralized once in [zorphyPointerToken]
/// (in the enclosing `patch.dart` library); this file is the lower library that
/// runs through it — the dependency to `patch_wire.dart` runs the other way,
/// which is why the canonical lives in `patch.dart` and not there (#846, #1462).
/// The two-line escape is no longer restated: both callers go through
/// [zorphyPointerToken].
