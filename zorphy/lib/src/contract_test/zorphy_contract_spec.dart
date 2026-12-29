import 'package:meta/meta.dart';

/// Which `@Zorphy*` annotation declared the archetype.
enum ZorphyArchetypeKind { value, entity, union, state, intent }

/// The type categories the sample synthesizer knows how to build.
enum ContractFieldTypeKind {
  string,
  int,
  double,
  num,
  bool,
  dateTime,
  duration,
  uri,
  bigInt,
  uint8List,
  enumType,
  list,
  set,
  map,
  nestedZorphy,
  object,
}

/// One resolved property of a generated concrete class.
@immutable
final class ZorphyContractFieldSpec {
  final String name;
  final String wireKey;

  /// The JSON pointer this field answers to, e.g. `/sequence`.
  final String pointerPath;

  final String dartTypeSource;
  final ContractFieldTypeKind typeKind;
  final bool isNullable;
  final List<String> enumValues;
  final ZorphyContractFieldSpec? elementType;
  final ZorphyContractFieldSpec? keyType;
  final ZorphyContractVariantSpec? nestedVariant;

  /// Whether the field participates in a `@ZorphyIntent`'s `intentDigest()`
  /// (`@ZorphyField(includeInDigest: false)` excludes it; default true).
  ///
  /// Mirrors `ZorphyFieldIr.includeInDigest` so the emitter's digest map and
  /// the generated digest agree (PR #1472 finding).
  final bool includeInDigest;

  /// Whether the field is excluded from the wire
  /// (`@ZorphyField(ignore: true)`); default false.
  ///
  /// Mirrors `ZorphyFieldIr.isIgnored`. Independent of [includeInDigest].
  final bool isIgnored;

  const ZorphyContractFieldSpec({
    required this.name,
    required this.dartTypeSource,
    required this.typeKind,
    String? wireKey,
    String? pointerPath,
    this.isNullable = false,
    this.enumValues = const <String>[],
    this.elementType,
    this.keyType,
    this.nestedVariant,
    this.includeInDigest = true,
    this.isIgnored = false,
  }) : wireKey = wireKey ?? name,
       pointerPath = pointerPath ?? '/${wireKey ?? name}';
}

/// One generated concrete class: a standalone archetype, or a union variant.
@immutable
final class ZorphyContractVariantSpec {
  final String concreteClassName;
  final String? discriminatorValue;
  final List<ZorphyContractFieldSpec> fields;

  /// Every JSON pointer `resolvePath` must answer, nested records included.
  final List<String> pointerPaths;

  /// `true` when the generated part routes `copyWith` through
  /// `_zorphyCopyWithIdentical(..., _sentinel)`, so an explicit `null` clears a
  /// nullable field. Verified from the emitted part, not assumed from the
  /// annotation kind.
  final bool supportsNullableClear;

  /// `true` when the concrete class exposes `fromTrusted`.
  final bool hasFromTrusted;

  const ZorphyContractVariantSpec({
    required this.concreteClassName,
    required this.fields,
    required this.pointerPaths,
    this.discriminatorValue,
    this.supportsNullableClear = true,
    this.hasFromTrusted = true,
  });
}

/// Everything needed to emit one `*_zorphy_contract_test.dart`.
@immutable
final class ZorphyContractSpec {
  final String sourceLibraryUri;
  final String archetypeName;
  final ZorphyArchetypeKind kind;
  final String discriminatorKey;
  final List<String> extraImports;
  final List<ZorphyContractVariantSpec> variants;

  /// For `@ZorphyIntent`: the payload field names that take part in the digest
  /// (empty = every payload field), read from the annotation's `identity`.
  final List<String> digestFieldNames;

  /// For `@ZorphyIntent`: the declared replay-safety, asserted against the
  /// generated class's `replaySafe` getter.
  final bool? replaySafe;

  /// For `@ZorphyIntent`: the declared wire/identity name; `null` means the
  /// generated class name (the annotation default).
  final String? intentName;

  const ZorphyContractSpec({
    required this.sourceLibraryUri,
    required this.archetypeName,
    required this.kind,
    required this.variants,
    this.discriminatorKey = r'$type',
    this.extraImports = const <String>[],
    this.digestFieldNames = const <String>[],
    this.replaySafe,
    this.intentName,
  });
}
