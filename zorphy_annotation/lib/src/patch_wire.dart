/// Wire codecs for the patch algebra (ISSUE-017, #192).
///
/// A patch crosses a process boundary — a VM Service link, a platform
/// channel, a WebView bridge — so its wire form is decoded at a TRUST
/// BOUNDARY. Untrusted input must never leak a raw `TypeError` or `CastError`
/// to the caller: every read here is an `is` test on the `Object?` the wire
/// handed over, and a value of the wrong shape becomes a [FieldViolation]
/// rather than a thrown cast, exactly the contract
/// `BoundaryCodecEmitter` keeps for entities (ISSUE-013).
///
/// ## The envelope
///
/// A polymorphic patch is carried as an envelope so a receiver knows which
/// patch class to build before it reads a single field:
///
/// ```json
/// {
///   "entityType": "Notification",
///   "patchKind": "shared",
///   "principalKey": "notif-42",
///   "ops": { "readAt": "2026-11-22T10:00:00.000Z" }
/// }
/// ```
///
/// `ops` is the patch's own [ZorphyPatch.toWire] map — unchanged fields are
/// absent from it, which is what keeps an IPC payload small. `principalKey` is
/// entity-level transport metadata (a patch names changes, not a row), so it
/// rides along without contributing to the decode.
///
/// ## A decoded delta is all-or-nothing
///
/// A list or map delta is either decoded in full or not at all. A partially
/// decoded delta would silently drop the operations that failed to parse, and
/// a patch that quietly loses an operation is data loss nobody sees — so a
/// single bad step fails the whole field, and [ListPatchDelta] / [MapPatchDelta]
/// are only built once every step has been read.
///
/// ## Why the stages are `part` files (#838)
///
/// The sharded mutation gate partitions mutant mass by FILE, so a shard can
/// never finish faster than the heaviest file it owns. This file once carried
/// every stage — 736 lines, 260 mutants against an ideal slice of 160 — which
/// pinned its shard at 1.6x the ideal however many shards were added. The
/// stages now live in the four `part` files below, each under the slice, and
/// [ZorphyPatchWire] is the delegating facade the generated code already calls:
/// its members and signatures are unchanged, so no emitted call site moved.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'boundary.dart';
import 'patch.dart';
import 'zorphy_wire_mode.dart';

part 'patch_wire/wire_value.dart';
part 'patch_wire/wire_member.dart';
part 'patch_wire/patch_decode.dart';
part 'patch_wire/op_decode.dart';

/// The field-level decode primitives a generated patch `fromWire` calls.
///
/// Every member is total: a value of the wrong shape appends a
/// [FieldViolation] and answers `null`, never a thrown cast.
///
/// The members are delegations: [ZorphyPatchWire] is the facade the emitted
/// code and the public surface are written against, and each stage's body sits
/// in the `part` file that owns it (`wire_value`, `wire_member`,
/// `patch_decode`, `op_decode`) so the mutation sweep's shards partition the
/// mass instead of one file setting the floor (#838).
abstract final class ZorphyPatchWire {
  /// The envelope key naming the entity (or hierarchy root) type.
  static const String entityTypeKey = 'entityType';

  /// The envelope key naming which patch class the ops belong to.
  static const String patchKindKey = 'patchKind';

  /// The envelope key carrying the patch's own `toWire()` map.
  static const String opsKey = 'ops';

  /// The envelope key carrying the principal key of the row being patched.
  ///
  /// Transport metadata: it names WHICH row a patch is for, and never
  /// contributes to the decoded patch.
  static const String principalKeyKey = 'principalKey';

  /// The names an envelope reserves: a generated patch field may not use one.
  ///
  /// A bare `toWire()` map keys each field by its own name, so a field called
  /// `ops` or `patchKind` would be mistaken for envelope metadata by [opsOf]
  /// and [opsPathOf] (#215). The emitters refuse such fields at generation
  /// time rather than shipping a wire format with a silent ambiguity.
  static const Set<String> reservedEnvelopeKeys = <String>{
    entityTypeKey,
    patchKindKey,
    opsKey,
    principalKeyKey,
  };

  /// The `patchKind` a hierarchy's shared patch answers to.
  static const String sharedPatchKind = 'shared';

  /// A short, bounded description of [value] for a violation's `actual`.
  static String describe(Object? value) => _describe(value);

  /// [value] as a [T], or a violation at [path].
  ///
  /// A `null` is a legitimate value only when [nullable]; a non-nullable field
  /// receiving `null` is a violation, so a corrupt payload cannot slip a
  /// `null` past a `T`-typed field.
  ///
  /// A nullable field's legitimate `null` and a failed read are both `null` in
  /// the value domain, so a caller that must tell them apart compares
  /// [violations] before and after the read (the emitted patch code does
  /// exactly that) rather than testing the answer.
  static T? as<T>(
    Object? value,
    String path,
    List<FieldViolation> violations, {
    bool nullable = false,
  }) => _as<T>(value, path, violations, nullable: nullable);

  /// [value] as a [num], preserving an integer rather than rounding it.
  ///
  /// A declared `num` field may carry a large `int` that a `double` cannot
  /// represent exactly (`9007199254740993` on the VM). Only a field declared
  /// `double` converts an integer with [asDouble].
  static num? asNum(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _asNum(value, path, violations);

  /// [value] as a `double`, accepting a JSON integer (`1` is a legal `1.0`).
  static double? asDouble(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _asDouble(value, path, violations);

  /// [value] as a [DateTime], accepting an ISO-8601 string.
  ///
  /// A `DateTime` reaches the wire as a string ([ZorphyPatch.toWire] leaves a
  /// raw `DateTime` untouched for a scalar field, so both spellings are legal).
  static DateTime? asDateTime(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _asDateTime(value, path, violations);

  /// [value] as a [Duration], carried on the wire as its microsecond count.
  ///
  /// A `Duration` has no JSON spelling of its own, so the wire form is a plain
  /// integer (`Duration.inMicroseconds`), which round-trips exactly. An
  /// in-process payload still carrying the instance is accepted as-is.
  static Duration? asDuration(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _asDuration(value, path, violations);

  /// [value] as a [Uri], carried on the wire as its string form.
  static Uri? asUri(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _asUri(value, path, violations);

  /// [value] as a [Uint8List], carried on the wire as a base64 `String`.
  static Uint8List? asUint8List(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _asUint8List(value, path, violations);

  /// The base64 wire form of [value] (the encode side of [asUint8List]).
  ///
  /// Nullable because a nullable field's encode expression reads
  /// `valueOrNull` twice (once to test, once to encode) and Dart does not
  /// promote a getter call: the helper keeps that read total instead.
  static String? base64Of(List<int>? value) =>
      value == null ? null : base64Encode(value);

  /// A `Map` key decoded from the string form a JSON transport forces on it.
  ///
  /// `jsonEncode` spells every map key as a `String`, so a `Map<int, V>` comes
  /// back as `{'1': …}` and a bare `as<int>` would report every entry as
  /// corrupt. This parses the string back into [K] for the primitive key types
  /// (plus `Duration`, `Uri` and `DateTime`) and accepts an in-process key of
  /// the right type unchanged. Pass [enumValues] (`K.values`) when [K] is an
  /// enum so its name resolves too.
  static K? mapKey<K>(
    Object? value,
    String path,
    List<FieldViolation> violations, {
    List<K>? enumValues,
  }) => _mapKey<K>(value, path, violations, enumValues);

  /// The wire spelling of one `Map` key (the encode side of [mapKey]).
  ///
  /// Throws an [ArgumentError] for a null key or a key type with no round-trip:
  /// a JSON object cannot carry either, and stringifying a null key silently
  /// would collapse it onto the string key "null" and lose entries on decode.
  static String mapKeyOf<K>(K key) => _mapKeyOf<K>(key);

  /// [value] as one of [values], matched by NAME rather than by index.
  ///
  /// An index would silently re-point every wire message the moment a value
  /// is inserted into the enum, so a name is the only stable spelling. A
  /// payload decoded in-process (no JSON hop) still carries the enum value
  /// itself, so an instance of [E] is accepted as-is.
  static E? enumByName<E extends Enum>(
    List<E> values,
    Object? value,
    String path,
    List<FieldViolation> violations, {
    E? unknownValue,
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
  }) => _enumByName<E>(
    values,
    value,
    path,
    violations,
    unknownValue: unknownValue,
    mode: mode,
  );

  /// [value] as a `Map<String, Object?>`.
  ///
  /// A map with non-String keys is refused rather than coerced: `'$key'` would
  /// invent string keys and hide the corruption.
  static Map<String, Object?>? asObject(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _asObject(value, path, violations);

  /// Re-paths [violations] under [path], for a nested decode's result.
  static List<FieldViolation> prefix(
    List<FieldViolation> violations,
    String path,
  ) => _prefix(violations, path);

  /// Escapes [key] as one RFC 6901 JSON Pointer token.
  ///
  /// Without this, a map key `a/b` appended to `/scores` reads as two segments
  /// and a key `~1` collides with `a/b` (#215). The implementation is the
  /// canonical [zorphyPointerToken] in `patch.dart`; the private copies this
  /// used to carry in `wire_member.dart` are gone (#1462).
  static String pointerToken(Object? key) => zorphyPointerToken(key);

  /// Declares that [key] must be present in [map], reporting a violation at
  /// `<path>/<key>` when it is absent.
  ///
  /// A missing member and an explicit `null` are different things: a nullable
  /// field's clear is `{'value': null}` and must decode, while `{'op': 'set'}`
  /// with no `value` is a corrupt descriptor that must fail (#215).
  static bool requireMember(
    Map<String, Object?> map,
    String key,
    String path,
    List<FieldViolation> violations,
  ) => _requireMember(map, key, path, violations);

  /// The `patchKind` [raw] carries, or `null` when it carries no envelope.
  static String? patchKindOf(Map<String, Object?> raw) => _patchKindOf(raw);

  /// The `entityType` [raw] carries, or `null` when it carries no envelope.
  static String? entityTypeOf(Map<String, Object?> raw) => _entityTypeOf(raw);

  /// The `principalKey` [raw] carries, if any.
  static Object? principalKeyOf(Map<String, Object?> raw) =>
      _principalKeyOf(raw);

  /// The patch ops [raw] carries, whether [raw] is an envelope or a bare
  /// `toWire()` map.
  ///
  /// A bare map is what a transport that already knows the patch kind carries
  /// (`p.toWire()`), so requiring an envelope everywhere would force every
  /// caller through a wrapper it does not need.
  static Map<String, Object?>? opsOf(
    Map<String, Object?> raw,
    String path,
    List<FieldViolation> violations,
  ) => _opsOf(raw, path, violations);

  /// The path prefix a field read sits under: `/ops` for an envelope, empty
  /// for a bare `toWire()` map.
  ///
  /// A violation must name the pointer a caller can see in the payload it
  /// sent, so a field read off an envelope's `ops` reports `/ops/<field>`
  /// rather than a path that only matches the bare form.
  static String opsPathOf(Map<String, Object?> raw) => _opsPathOf(raw);

  /// One field's value, unwrapping the explicit-set spelling a peer may send
  /// in place of the bare value (`toWire()` writes the bare value, so both are
  /// accepted).
  ///
  /// The explicit set is a [PatchWireSet], never a map with an `op` key: a map
  /// field is allowed to contain a literal `op` entry, and reading that as a
  /// descriptor silently lost the field (#215).
  static Object? fieldValue(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _fieldValue(value, path, violations);

  /// The delta [raw] carries for a list field, or `null` when it could not be
  /// decoded in full.
  ///
  /// [decodeElement] decodes one element of the list's `E`; the emitted call
  /// site knows that type, and the delta's ops must carry it.
  static ListPatchDelta<E>? listDelta<E>(
    Object? raw,
    String path,
    List<FieldViolation> violations,
    E? Function(Object? value, String path, List<FieldViolation> violations)
    decodeElement,
  ) => _listDelta<E>(raw, path, violations, decodeElement);

  /// The atomic list [raw] carries for a list field, or `null` when it could
  /// not be decoded in full (zorphy#248).
  ///
  /// A list field is patched by whole-value replacement, so its wire form is a
  /// bare JSON array rather than a `{'ops': [...]}` delta. [decodeElement]
  /// decodes one element of the list's `E`; the emitted call site knows that
  /// type. All-or-nothing, like [listDelta]: a single bad element nullifies the
  /// whole read instead of shipping a silently short list.
  static List<E>? listValue<E>(
    Object? raw,
    String path,
    List<FieldViolation> violations,
    E? Function(Object? value, String path, List<FieldViolation> violations)
    decodeElement,
  ) => _listValue<E>(raw, path, violations, decodeElement);

  /// The atomic map [raw] carries for a map field, or `null` when it could not
  /// be decoded in full.
  static Map<K, V>? mapValue<K, V>(
    Object? raw,
    String path,
    List<FieldViolation> violations, {
    required K? Function(
      Object? value,
      String path,
      List<FieldViolation> violations,
    )
    decodeKey,
    required V? Function(
      Object? value,
      String path,
      List<FieldViolation> violations,
    )
    decodeValue,
  }) => _mapValue<K, V>(
    raw,
    path,
    violations,
    decodeKey: decodeKey,
    decodeValue: decodeValue,
  );

  /// A `Set` field's wire value (a JSON array) decoded into a [Set], with
  /// strict-mode duplicate detection (#1451 / issue #1024 parity): in strict
  /// mode a repeated element is a named `duplicateElement` violation and the
  /// read fails, instead of the silent cardinality loss a bare `toSet()`
  /// causes; tolerant mode dedups.
  static Set<E>? setValue<E>(
    Object? raw,
    String path,
    List<FieldViolation> violations, {
    required bool strict,
    required E? Function(
      Object? value,
      String path,
      List<FieldViolation> violations,
    )
    decodeElement,
  }) {
    final list = _listValue<E>(raw, path, violations, decodeElement);
    if (list == null) return null;
    if (strict) {
      final seen = <E>{};
      for (var i = 0; i < list.length; i++) {
        if (!seen.add(list[i])) {
          violations.add(
            FieldViolation(
              path: '$path/$i',
              expected: 'unique Set element (strict mode)',
              actual: _describe(list[i]),
              code: 'duplicateElement',
            ),
          );
          return null;
        }
      }
    }
    return list.toSet();
  }

  /// The delta [raw] carries for a map field, or `null` when it could not be
  /// decoded in full.
  ///
  /// A MAP without the `ops` key is a replacement (every field key is a
  /// literal key); a LIST is an ordered step sequence; and the wrapped
  /// `{"ops": [...]}` envelope that `MapPatchDelta.toWire()` emits is read as
  /// its ops sequence, so `toWire()` round-trips instead of collapsing to a
  /// replacement keyed `ops` (#1445). A literal replacement map is read by
  /// `mapValue`, not `mapDelta`, which is what keeps a literal `ops` key
  /// unambiguous (#215).
  ///
  /// [decodeKey] and [decodeValue] decode one `K` and one `V`; the emitted call
  /// site knows both types statically, so no reflection is needed here — a
  /// type variable carries no static members to read, and `String`-keyed JSON
  /// means an int- or enum-keyed map must be re-read by its wire spelling at
  /// the one place that knows what that spelling is.
  static MapPatchDelta<K, V>? mapDelta<K, V>(
    Object? raw,
    String path,
    List<FieldViolation> violations, {
    required K? Function(
      Object? value,
      String path,
      List<FieldViolation> violations,
    )
    decodeKey,
    required V? Function(
      Object? value,
      String path,
      List<FieldViolation> violations,
    )
    decodeValue,
  }) => _mapDelta<K, V>(
    raw,
    path,
    violations,
    decodeKey: decodeKey,
    decodeValue: decodeValue,
  );

  /// A `String` map key — the JSON spelling every key arrives as.
  ///
  /// Shipped as a named member so an emitted `Map<String, V>` field passes a
  /// tear-off instead of a closure.
  static String? stringKey(
    Object? value,
    String path,
    List<FieldViolation> violations,
  ) => _stringKey(value, path, violations);

  /// The delta [raw] carries for a set field, or `null` when it could not be
  /// decoded in full.
  ///
  /// A bare JSON array is a whole-value replacement (one [SetReplaceAll]); the
  /// wrapped `{'ops': [...]}` envelope that [SetPatchDelta.toWire] emits is the
  /// element-level delta. Because a set replacement is always an array and a
  /// delta always an object, the two shapes are unambiguous — unlike a map
  /// replacement, which is also an object and needs the `ops` key to tell them
  /// apart (#215). All-or-nothing, like [listDelta]/[mapDelta]: a single bad
  /// step nullifies the whole read instead of shipping a silently short set.
  ///
  /// [decodeElement] decodes one element of the set's [E]; the emitted call
  /// site knows that type statically, and the delta's ops must carry it.
  static SetPatchDelta<E>? setDelta<E>(
    Object? raw,
    String path,
    List<FieldViolation> violations,
    E? Function(Object? value, String path, List<FieldViolation> violations)
    decodeElement,
  ) => _setDelta<E>(raw, path, violations, decodeElement);
}

/// The unambiguous spelling of an explicit field set on the wire.
///
/// A bare value (what `toWire()` emits) and a [PatchWireSet] both decode, but
/// a literal `Map` that happens to contain an `op` key is ALWAYS a literal map
/// — it can no longer be misread as an operation descriptor (#215).
final class PatchWireSet {
  const PatchWireSet(this.value);

  /// The value to set — `null` is a valid clear for a nullable field.
  final Object? value;
}

/// A whole-value replacement for a nested field, as opposed to a
/// [PatchNested]-style edit of the existing value.
///
/// `diff()` writes the replacement sub-entity itself into the patch map, and
/// the generated `toWire()` wraps it here so the decoder never mistakes it for
/// a field-keyed nested patch map (#215).
final class PatchWireReplacement {
  const PatchWireReplacement(this.value);

  /// The replacement sub-entity.
  final Object? value;
}
