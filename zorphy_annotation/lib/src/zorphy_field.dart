/// The typed field descriptor behind the generated `<Entity>Fields` classes
/// (issue #247).
///
/// A [ZorphyField] is one field of an entity [T]: its name, wire key, JSON
/// Pointer, and the get/set pair that reads and rebuilds the entity — the
/// same accessor shape the lens layer emits, exposed as a first-class,
/// queryable descriptor. Generated code emits one `static const` per payload
/// field on `abstract final class <Entity>Fields`; the descriptor's methods
/// build [ZorphyFilter]/[ZorphySort] predicates
/// (`price.lessThan(100)`, `id.startsWith('p')`, `name.asc()`) and its
/// [lens] bridge converts it to a [ZorphyLens] so consumers of the lens API
/// can take a field where a lens is expected — this library builds on the
/// lens layer rather than duplicating it.
library;

import 'lens.dart';

part 'zorphy_field/extensions_and_index.dart';

/// A typed accessor and query handle for one value [V] inside an entity [T].
///
/// Both parameters carry an explicit `Object?` bound even though it is the
/// implicit one: the annotation form (`@ZorphyField()`) passes no type
/// arguments, and an unconstrained parameter makes that inference fall back to
/// `dynamic`, which `strict-inference` reports as
/// `inference_failure_on_instance_creation` at every annotation site. A
/// declared bound makes the fallback the bound instead, so a consumer can
/// enable strict-inference (issue #1210).
final class ZorphyField<T extends Object?, V extends Object?> {
  /// The field name, exactly as declared on the entity.
  final String name;

  /// The wire key the generated codec reads and writes.
  ///
  /// The generator sets this to the field name unless the declaration carries
  /// `@ZorphyField(wireName: …)` (or a recognized `@JsonKey(name: …)`) —
  /// [wireName] is the declared override. The annotation form defaults it to
  /// `''`; only a runtime descriptor gets a resolved key.
  final String jsonKey;

  /// The RFC 6901 JSON Pointer addressing the field on the wire
  /// (e.g. `/price`).
  final String pointer;

  /// The declared wire-key override from `@ZorphyField(wireName: …)`, or
  /// `null` when the field keeps its Dart name on the wire (zorphy#1025).
  final String? wireName;

  /// Whether the field is excluded from the wire surface
  /// (`@ZorphyField(ignore: true)`): it stays a constructor field and a patch
  /// member, but `toWire` never writes it and `fromWire` never reads it.
  final bool ignore;

  /// Whether `toWire` writes an explicit `null` key for a nullable field
  /// (`@ZorphyField(includeIfNull: false)`), or omits the key instead
  /// (issue #1275).
  ///
  /// `null` leaves the emitter's existing rule in place (omit for a plain
  /// nullable field, write `null` for a defaulted one). `false` guarantees
  /// omission even when the field carries a constructor default; `true`
  /// guarantees an explicit `null` key.
  final bool? includeIfNull;

  /// The fallback enum constant used when `fromWire` meets a wire enum name
  /// that is not in the enum's values (`@ZorphyField(unknownEnumValue: …)`,
  /// issue #1275).
  ///
  /// In tolerant mode an unrecognized wire string resolves to this constant
  /// without recording a `FieldViolation`, so a forward-compatible consumer
  /// can decode a payload carrying a newer enum member. `null` keeps the
  /// strict-by-name behavior.
  final Enum? unknownEnumValue;

  /// Whether the field participates in a `@ZorphyIntent`'s identity digest
  /// (`intentDigest()`), default `true` (zorphy#1273).
  ///
  /// `false` keeps the field COMPLETE on the wire (`toWire`/`fromWire`, so a
  /// crash-recovery checkpoint still restores it) while leaving it out of the
  /// durable identity hash: an ephemeral or sensitive payload (a refreshed
  /// access slot, a nonce) survives the checkpoint without making two
  /// logically identical intents digest differently. It is independent of
  /// [ignore]: an ignored field is absent from both the wire and the digest.
  final bool includeInDigest;

  final V Function(T instance)? _get;

  final T Function(T instance, V value)? _set;

  /// Reads the field value out of [instance].
  ///
  /// Non-null on every RUNTIME descriptor the generator emits. An annotation
  /// usage (`@ZorphyField(wireName: 'id')`) carries no accessors, so reading
  /// this on one is a programming error — reported as a descriptive
  /// [StateError] rather than a raw null-check [TypeError] (#1462).
  V Function(T instance) get get {
    final getter = _get;
    if (getter == null) {
      throw StateError(
        'ZorphyField<$T, $V> "$name" has no runtime getter: it was declared in '
        'annotation form (a bare @ZorphyField metadata) with no accessor, so '
        'its value cannot be read. Use a generated <Entity>Fields member, which '
        'carries the runtime accessors.',
      );
    }
    return getter;
  }

  /// Returns a copy of [instance] with only this field replaced by [value].
  ///
  /// Throws a descriptive [StateError] when the field was declared in annotation
  /// form with no write accessor, same as [get] (#1462).
  T Function(T instance, V value) get set {
    final setter = _set;
    if (setter == null) {
      throw StateError(
        'ZorphyField<$T, $V> "$name" has no runtime setter: it was declared in '
        'annotation form (a bare @ZorphyField metadata) with no accessor, so '
        'its value cannot be written. Use a generated <Entity>Fields member, '
        'which carries the runtime accessors.',
      );
    }
    return setter;
  }

  /// Creates a field descriptor (runtime form) or declares field wire
  /// metadata (annotation form).
  ///
  /// The runtime form passes [name], [jsonKey], [pointer], [_get] and [_set];
  /// the annotation form `@ZorphyField(wireName: 'id', ignore: true)` passes
  /// only the declared metadata, so the accessor pair is optional.
  const ZorphyField({
    this.name = '',
    this.jsonKey = '',
    this.pointer = '',
    this._get,
    this._set,
    this.wireName,
    this.ignore = false,
    this.includeIfNull,
    this.unknownEnumValue,
    this.includeInDigest = true,
  });

  /// This field as a lens over the entity — the lens layer's accessor,
  /// unchanged.
  ZorphyLens<T, V> get lens =>
      ZorphyLens<T, V>(path: pointer, get: get, set: set);

  /// This field with its value type erased to [Object], so it can sit in a
  /// heterogeneous `<Entity>Fields.all` registry and still be WRITTEN through.
  ///
  /// [set] is a function-typed field, which makes this class invariant in
  /// [V]: a `ZorphyField<T, String>` is not a `ZorphyField<T, Object?>`, and
  /// Dart only reports that when `.set` is first read (zorphy#301). The
  /// erased field is a NEW descriptor whose `set` takes any value and
  /// performs the `as V` check itself, so a correctly typed value goes
  /// through and a mistyped one fails as a [TypeError] — the same contract
  /// `copyWith` has.
  ZorphyField<T, Object?> get asObject => ZorphyField<T, Object?>(
    name: name,
    jsonKey: jsonKey,
    pointer: pointer,
    wireName: wireName,
    ignore: ignore,
    includeIfNull: includeIfNull,
    unknownEnumValue: unknownEnumValue,
    includeInDigest: includeInDigest,
    get: (instance) => get(instance),
    set: (instance, value) => set(instance, value as V),
  );

  @override
  String toString() => '$name($pointer)';
}

/// Ordering predicates for fields whose value is [Comparable] — the shapes
/// `double`, `int`, `String`, `DateTime` and friends.
///
