/// Typed wire codec tables for polymorphic archetype families
/// (arrrrny/zorphy#1187).
///
/// A family of `@ZorphyIntent` or `@ZorphyUnion` archetypes already owns a
/// generated `toWire()` / `fromWire()` per concrete class. Consumers that
/// persist or replay those values (durable journals, reaction buses) still had
/// to hand-write a `switch` mapping each runtime type to a stable type name and
/// its `(typeName, wire)` pair back. [ZorphyWireCodecTable] is that mapping as
/// one typed, generated value: an entry per concrete archetype, keyed by the
/// stable wire type name, with the encode/decode pair reused from the existing
/// generated codecs.
///
/// This library is pure Dart: it declares no dependency beyond the core
/// library, so it stays in Layer 0 beside the archetype annotations and
/// nothing here names a consumer's concepts.
library;

/// One codec entry of a [ZorphyWireCodecTable]: a stable wire type name plus
/// the encode/decode pair and the runtime-type predicate that selects it.
///
/// [matches] is what maps a VALUE to its entry: the table walks its entries in
/// declaration order and the first entry whose predicate accepts the value owns
/// it. [encode] then receives that same value typed as [T], and [decode] turns
/// its wire map back into a [T].
final class ZorphyWireCodecEntry<T> {
  /// The stable wire type name this entry answers to.
  ///
  /// It is the key [ZorphyWireCodecTable.decodeWire] looks up and the value
  /// [ZorphyWireCodecTable.typeNameOf] reports, so a persisted `(typeName,
  /// wire)` pair resolves to exactly this codec.
  final String typeName;

  /// Whether [value] is the runtime type this entry encodes.
  ///
  /// Takes `Object?` because it runs before the value is known to be a [T];
  /// the table only calls [encode] once this predicate has accepted.
  final bool Function(Object? value) matches;

  /// Encodes a matched value into its wire map.
  final Map<String, Object?> Function(T value) encode;

  /// Decodes a wire map into a [T], or `null` when the wire does not carry
  /// that shape.
  final T? Function(Map<String, Object?> wire) decode;

  const ZorphyWireCodecEntry({
    required this.typeName,
    required this.matches,
    required this.encode,
    required this.decode,
  });
}

/// A deterministic lookup table from a stable wire type name to its
/// [ZorphyWireCodecEntry].
///
/// The table is total and fail-closed: an unknown [typeName], an unregistered
/// value, a matched value that is not a [Base], and a wire map the owning
/// decoder rejects all answer `null` instead of falling back to a dynamic
/// guess.
///
/// A table is emitted by the library that declares the family root and maps
/// only the concrete archetypes that library declares. When a family's leaves
/// are split across libraries, each library's table covers its own leaves and
/// a value declared in a sibling library answers `null` here instead of
/// resolving through a codec this library cannot name: keep a codec family in
/// one library when every leaf must round-trip through a single table.
final class ZorphyWireCodecTable<Base> {
  /// The entries by type name. A [Map] literal keeps declaration order, so
  /// [typeNameOf] and [encodeWire] resolve the same value to the same entry on
  /// every run.
  final Map<String, ZorphyWireCodecEntry<Base>> _entries;

  /// Builds the table from [entries], keyed by [ZorphyWireCodecEntry.typeName].
  ///
  /// A type name must be unique across the table: a duplicate is a programming
  /// error ([StateError]) because the silent last-entry-wins the map literal
  /// used to perform would corrupt which codec a wire name resolves to, and the
  /// generated tables never emit a duplicate (#1462).
  ZorphyWireCodecTable(Iterable<ZorphyWireCodecEntry<Base>> entries)
    : _entries = _buildCodecTable(entries);
  Iterable<String> get typeNames => _entries.keys;

  /// The entry registered under [typeName], or `null` when none is.
  ZorphyWireCodecEntry<Base>? entryFor(String typeName) => _entries[typeName];

  /// The type name of [value]'s entry, or `null` when no entry matches it.
  String? typeNameOf(Object? value) {
    if (value == null) return null;
    for (final entry in _entries.values) {
      if (entry.matches(value)) return entry.typeName;
    }
    return null;
  }

  /// The wire map of [value], or `null` when no entry matches it or when
  /// [value] is not a [Base].
  ///
  /// [ZorphyWireCodecEntry.matches] is a hand-writable predicate, so an entry
  /// can accept a value the table cannot encode. The cast to [Base] is guarded
  /// so that case answers `null` (the documented total contract) instead of
  /// throwing a [TypeError].
  Map<String, Object?>? encodeWire(Object? value) {
    if (value == null) return null;
    if (value is! Base) return null;
    for (final entry in _entries.values) {
      if (entry.matches(value)) return entry.encode(value as Base);
    }
    return null;
  }

  /// Decodes [wire] as [typeName]'s entry, or `null` when the name is unknown
  /// or the entry's decoder rejects the map.
  ///
  /// The decoder's own failure is part of the contract: a malformed map is a
  /// clean `null`, never a leaked cast error at the boundary.
  Base? decodeWire(String typeName, Map<String, Object?> wire) {
    final entry = _entries[typeName];
    if (entry == null) return null;
    try {
      return entry.decode(wire);
    } on Object {
      return null;
    }
  }
}

/// Builds the name→entry map, refusing a duplicate
/// [ZorphyWireCodecEntry.typeName] with a [StateError] instead of the silent
/// last-entry-wins a map literal would perform (#1462). A top-level generic
/// helper (not a static method) so it can carry the type parameter.
Map<String, ZorphyWireCodecEntry<T>> _buildCodecTable<T>(
  Iterable<ZorphyWireCodecEntry<T>> entries,
) {
  final byName = <String, ZorphyWireCodecEntry<T>>{};
  for (final entry in entries) {
    if (byName.containsKey(entry.typeName)) {
      throw StateError(
        'ZorphyWireCodecTable: duplicate typeName "${entry.typeName}" — a '
        'wire type name must be unique across the table; the generated tables '
        'never emit one and a silent last-wins would corrupt codec resolution.',
      );
    }
    byName[entry.typeName] = entry;
  }
  return Map<String, ZorphyWireCodecEntry<T>>.unmodifiable(byName);
}
