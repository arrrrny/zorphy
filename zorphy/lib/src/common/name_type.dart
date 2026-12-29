class NameType {
  final String name;
  final String? type;

  /// Creates a simple name/type pair.
  NameType(this.name, this.type);

  @override
  /// Returns a readable representation of the pair.
  String toString() => "$name: $type";

  @override
  /// Compares two NameType instances by value.
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NameType &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          type == other.type;

  @override
  /// Returns a hash code derived from name and type.
  int get hashCode => name.hashCode ^ (type.hashCode);
}

class NameTypeClassComment {
  final String name;
  final String? type;
  final String? className;
  final String? comment;
  final JsonKeyInfo? jsonKeyInfo;
  final List<String> additionalAnnotations;
  final bool isEnum;
  final List<String> enumValues;
  final bool isGetterOnly;

  /// The names of enum types used as an element/value of this field's
  /// collection type (`{'Status'}` for a `List<Status>` or a
  /// `Map<String, Status>`), or the empty set otherwise.
  ///
  /// [isEnum] describes only a field typed directly by an enum. A collection
  /// element is a different type from the field itself, so the IR records the
  /// enum names separately and the patch wire codec uses them to classify a
  /// collection element as an enum (issue #1002).
  final Set<String> enumElementTypes;

  /// The names of wire types used as this field's own type or as a
  /// collection element/value (`{'PriceWire'}` for a `PriceWire` or
  /// `List<PriceWire>` field), or the empty set otherwise.
  ///
  /// A wire type declares the Zorphy wire contract itself (a static
  /// `fromWire` returning a `ZorphyBoundaryResult`, an instance `toWire`)
  /// without being a node of this patch's hierarchy. The patch wire codec
  /// decodes such a value through its own `fromWire` and encodes it through
  /// `toWire`, exactly like the boundary codec (arrrrny/zorphy#1182, the
  /// patch-side remainder of #1035).
  final Set<String> wireElementTypes;

  /// For each name in [wireElementTypes] whose wire contract is delegated to a
  /// directly implemented interface, that interface's name
  /// (arrrrny/zorphy#1238).
  ///
  /// The patch wire decoder prefers the interface codec and casts back to the
  /// field type, exactly like the boundary codec.
  final Map<String, String> wireInterfaceCodecs;

  /// The declared WIRE key (`@ZorphyField(wireName: …)` / `@JsonKey(name: …)`),
  /// or `null` when the wire key is [name] (zorphy#1025).
  final String? wireName;

  /// Whether the field is excluded from the wire surface
  /// (`@ZorphyField(ignore: true)`, zorphy#1025).
  final bool ignore;

  /// The member that names a collection element's identity, or `null` when
  /// the element type has no stable identity.
  ///
  /// `'principalKey'` for a Zorphy entity element: the emitted patch diffs a
  /// `List<T>` through `ListPatchDelta.diffKeyed` with
  /// `keyOf: (element) => element.principalKey` (#1001). A list of primitives
  /// or an unkeyed element keeps the wholesale replacement.
  final String? elementKey;

  /// The declared `@ZorphyField(unknownEnumValue: …)` enum constant, kept as
  /// its raw source expression (`null` when the field declares none). The
  /// patch wire decode threads it to every enum element (#1451).
  final String? unknownEnumValue;

  /// Whether the field is omitted from `toWire()` when its whole value is
  /// `null` (`@ZorphyField(includeIfNull: false)`); defaults to `true`
  /// (include). The patch wire encode honours it (#1451).
  final bool includeIfNull;

  /// Creates a name/type pair with optional class and annotation metadata.
  NameTypeClassComment(
    this.name,
    this.type,
    this.className, {
    this.comment,
    this.jsonKeyInfo,
    this.additionalAnnotations = const [],
    this.isEnum = false,
    this.enumValues = const [],
    this.isGetterOnly = false,
    this.enumElementTypes = const {},
    this.wireElementTypes = const {},
    this.wireInterfaceCodecs = const {},
    this.elementKey,
    this.wireName,
    this.ignore = false,
    this.unknownEnumValue,
    this.includeIfNull = true,
  });

  @override
  /// Returns a readable representation with class context.
  String toString() => "$name: $type ($className)";

  @override
  /// Compares two NameTypeClassComment instances by value.
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NameTypeClassComment &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          type == other.type &&
          className == other.className &&
          isGetterOnly == other.isGetterOnly;

  @override
  /// Returns a hash code derived from name, type, and className.
  int get hashCode =>
      name.hashCode ^
      type.hashCode ^
      className.hashCode ^
      isGetterOnly.hashCode;
}

class NameTypeClassCommentData<TMeta1> {
  final String name;
  final String? type;
  final String? className;
  final String? comment;
  final TMeta1? meta1;

  /// Creates a name/type pair with custom metadata.
  NameTypeClassCommentData(
    this.name,
    this.type,
    this.className, {
    this.comment,
    this.meta1,
  });
}

/// Stores information extracted from @JsonKey annotations
class JsonKeyInfo {
  final String? name;
  final bool? ignore;
  final dynamic defaultValue;
  final bool? required;
  final bool? includeIfNull;
  final bool? includeFromJson;
  final bool? includeToJson;
  final bool? disallowNullValue;
  final String? toJson;
  final String? fromJson;
  final String? converter;

  /// The `unknownEnumValue:` argument, kept as its raw source expression
  /// (e.g. `ParserType.empty`). json_serializable turns it into
  /// `$enumDecodeNullable(map, v, unknownValue: ...)`; dropping it makes the
  /// generated `fromJson` throw on an unknown enum wire value (issue #2054).
  final String? unknownEnumValue;

  /// Creates a JsonKeyInfo record with optional parameters.
  const JsonKeyInfo({
    this.name,
    this.ignore,
    this.defaultValue,
    this.required,
    this.includeIfNull,
    this.includeFromJson,
    this.includeToJson,
    this.disallowNullValue,
    this.toJson,
    this.fromJson,
    this.converter,
    this.unknownEnumValue,
  });

  /// Generates the annotation string representation.
  ///
  /// Returns the annotation **without** a leading `@` because
  /// code_builder's `DartEmitter` automatically prefixes annotations
  /// with `@` when emitting. Including `@` here would produce `@@`.
  String toAnnotationString({bool includeDefaultValue = true}) {
    final params = <String>[];

    if (name != null) params.add("name: '$name'");
    if (ignore != null) params.add("ignore: $ignore");
    if (includeDefaultValue && defaultValue != null) {
      params.add("defaultValue: $defaultValue");
    }
    if (required != null) params.add("required: $required");
    if (includeIfNull != null) params.add("includeIfNull: $includeIfNull");
    if (includeFromJson != null) {
      params.add("includeFromJson: $includeFromJson");
    }
    if (includeToJson != null) params.add("includeToJson: $includeToJson");
    if (disallowNullValue != null) {
      params.add("disallowNullValue: $disallowNullValue");
    }
    if (toJson != null) params.add("toJson: $toJson");
    if (fromJson != null) params.add("fromJson: $fromJson");
    if (converter != null) params.add("converter: $converter");
    if (unknownEnumValue != null) {
      params.add("unknownEnumValue: $unknownEnumValue");
    }

    if (params.isEmpty) return "JsonKey()";
    return "JsonKey(${params.join(", ")})";
  }

  /// Returns true when at least one annotation parameter is set.
  bool get hasAnnotations => params.isNotEmpty;

  /// Lists which JsonKey parameters are present.
  List<String> get params {
    final result = <String>[];
    if (name != null) result.add("name");
    if (ignore != null) result.add("ignore");
    if (defaultValue != null) result.add("defaultValue");
    if (required != null) result.add("required");
    if (includeIfNull != null) result.add("includeIfNull");
    if (includeFromJson != null) result.add("includeFromJson");
    if (includeToJson != null) result.add("includeToJson");
    if (disallowNullValue != null) result.add("disallowNullValue");
    if (toJson != null) result.add("toJson");
    if (fromJson != null) result.add("fromJson");
    if (converter != null) result.add("converter");
    if (unknownEnumValue != null) result.add("unknownEnumValue");
    return result;
  }
}
