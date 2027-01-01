/// The field a boundary codec reads or writes.
///
/// Part of `boundary_codec_emitter.dart`; see the facade for the emitter.
part of '../boundary_codec_emitter.dart';

final class BoundaryField {
  /// The Dart field name (the getter the codec reads).
  final String name;

  /// The declared type, e.g. `String`, `DateTime?`, `List<OrderLine>`.
  final String type;

  /// Whether the declared type is an `enum` (issue #313).
  ///
  /// An enum field encodes as its `.name` and decodes by name (mirroring the
  /// patch wire path's `ZorphyPatchWire.enumByName`), instead of the plain
  /// scalar reified `is` test that records a TYPE violation for a wire string.
  final bool isEnum;

  /// The names of enum types used as elements/values of this field's
  /// collection type (`{'AccountTier'}` for `List<AccountTier>`), from the
  /// analyzer-resolved IR (issue #313 review). A collection's element is a
  /// different type from the field, so [isEnum] cannot describe it; the codec
  /// consults this set when classifying collection elements.
  final Set<String> enumElementTypes;

  /// The enum type names in this field's type tree that declare a complete wire
  /// codec (`fromWire` + `toWire`); the boundary codec uses those instead of
  /// the name path (issue #1719). Clean names, looked up with `_stripNullable`.
  final Set<String> enumWireTypes;

  /// The declared constructor default for this field, already lowered into
  /// generated-library scope, or `null` when the spec declares none (or the
  /// generated class cannot resolve it).
  ///
  /// An ABSENT wire key decodes to this value instead of a violation; a key
  /// that is present but ill-typed still records its [FieldViolation]. The
  /// trusted constructor carries the same default, so the fallback and the
  /// constructor agree by construction.
  final String? defaultValue;

  /// The names of types appearing in this field's type (itself or as a type
  /// argument) that are Zorphy wire types of their own: decoded through their
  /// own `fromWire`, never a reified `is` test (arrrrny/zorphy#1035).
  final Set<String> wireElementTypes;

  /// For each name in [wireElementTypes] whose wire contract is delegated to a
  /// directly implemented interface, that interface's name
  /// (arrrrny/zorphy#1238).
  ///
  /// The decoder emits `<interface>.fromWire(...)` and casts the decoded value
  /// back to the field type, so a field typed as a sealed union root decodes
  /// its GraphQL `__typename` wire form without losing the sealed type.
  final Map<String, String> wireInterfaceCodecs;

  /// The declared WIRE key (`@ZorphyField(wireName: …)` / `@JsonKey(name: …)`),
  /// or `null` when the wire key is [name] (zorphy#1025).
  final String? wireName;

  /// Whether the field is excluded from the wire surface
  /// (`@ZorphyField(ignore: true)`): `toWire` never writes it and `fromWire`
  /// never reads it (zorphy#1025).
  final bool ignore;

  /// The declared `@ZorphyField(includeIfNull: …)` override, or `null` for
  /// the default null-key policy (issue #1275).
  final bool? includeIfNull;

  /// The declared `@ZorphyField(unknownEnumValue: …)` enum constant
  /// expression (`Tier.unknown`), or `null` (issue #1275).
  final String? unknownEnumValue;

  const BoundaryField({
    required this.name,
    required this.type,
    this.isEnum = false,
    this.enumElementTypes = const {},
    this.enumWireTypes = const {},
    this.wireElementTypes = const {},
    this.wireInterfaceCodecs = const {},
    this.defaultValue,
    this.wireName,
    this.ignore = false,
    this.includeIfNull,
    this.unknownEnumValue,
  });

  /// The key this field takes on the wire: the declared override, else [name].
  String get wireKey => wireName ?? name;

  /// Whether the declaration is nullable (`String?`).
  bool get isNullable => type.trim().endsWith('?');

  /// [type] with any trailing `?` and the `$`/`$$` declaration prefixes
  /// stripped, so the value is a legal Dart type reference.
  String get baseType {
    final trimmed = type.trim();
    final withoutNull = trimmed.endsWith('?')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    return withoutNull.replaceAll(r'$', '');
  }

  @override
  String toString() => '$type $name';
}

/// How a declared field type maps onto the wire.
enum _Shape {
  /// A `DateTime`, decoded from an ISO-8601 string and emitted back as one.
  dateTime,

  /// A `double`/`num`, which a JSON payload may deliver as an `int`.
  number,

  /// A `Duration`, carried on the wire as its microsecond count.
  duration,

  /// A `Uint8List`, carried on the wire as a base64 `String`.
  uint8List,

  /// A `Uri`, carried on the wire as its string form.
  uri,

  /// A `List<T>` — decoded element-wise, because a decoded `List<dynamic>` is
  /// never a `List<T>` whatever its elements are.
  list,

  /// A `Map<String, V>` — decoded entry-wise for the same reason.
  map,

  /// A `Set<T>` (issue #1024) — decoded element-wise from its wire `List`,
  /// rejecting a duplicate element in [ZorphyWireMode.strict] and dedup'ing it
  /// in [ZorphyWireMode.tolerant]; encoded back as a non-growable
  /// `List<Object?>` (a raw `Set` is not JSON-encodable), sorted for
  /// primitive/enum elements so the canonical digest is host-independent.
  set,

  /// Another node of the hierarchy: recurse through its own
  /// `fromWire`/`toWire` and re-path its violations.
  node,

  /// A type parameter of the enclosing generic class (`T`, `List<T>`,
  /// `Map<String, T>`): routed through the codec parameter the emitter
  /// declares for it (`encodeT` / `decodeT`) instead of a reified `is` test.
  typeParam,

  /// Anything else (`String`, `int`, `bool`, …): one reified `is` test against
  /// the declared type, which is total for every type and throws for none.
  ///
  /// A type with its own wire form ([duration], [uint8List], [uri]) is
  /// classified before this bucket; enums are [enumValue].
  scalar,

  /// An `enum` field (issue #313): encoded as its `.name` and decoded by name
  /// through `ZorphyPatchWire.enumByName`, mirroring the patch wire path so a
  /// wire string resolves to the enum constant (a `FieldViolation` at the
  /// field pointer when no name matches) instead of a TYPE violation.
  enumValue,

  /// A `ZorphyPatch<T>` field (issue #600): a partial aggregate mutation.
  /// Encoded through the patch's own `toWire()` and decoded through the
  /// concrete `<T>Patch.fromWire`, re-pathing its violations — the patch's
  /// `toWire()`/`fromWire(raw)` signatures carry no recursion arguments, so
  /// this is a distinct shape from [node] rather than a node reuse.
  patch,
}

/// Emits `fromWire` / `toWire` members for the nodes of a polymorphic
/// hierarchy.
///
/// [trustedConstructor] names the zero-copy constructor a leaf decode calls
/// (ISSUE-003/#178 emits `fromTrusted`); a test or an alternative class shape
/// can pin its own and keep the codec unchanged.
