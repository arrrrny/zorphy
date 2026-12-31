/// Operational edits on a map field: [MapPatchOp] and its variants.

part of 'patch.dart';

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
          ZorphyCollections.equals(other.value, value);

  @override
  int get hashCode => Object.hash(key, _hashableElement(value));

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
