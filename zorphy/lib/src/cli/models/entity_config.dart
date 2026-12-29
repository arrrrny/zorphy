export '../../archetype.dart';

import '../../archetype.dart';

/// Legacy semantic kind retained for source compatibility with callers of
/// [EntityConfig]. New CLI/MCP inputs use [ZorphyArchetype] directly.
enum ZorphyKind { entity, valueObject }

/// One variant of a `@ZorphyUnion` scaffold.
class UnionVariantDefinition {
  final String name;
  final List<FieldDefinition> fields;

  const UnionVariantDefinition({required this.name, this.fields = const []});

  String get className {
    final clean = name.replaceAll(RegExp(r'^\$+'), '');
    final parts = clean.split(RegExp(r'[_\s\-]+'));
    return parts
        .map(
          (part) => part.isEmpty
              ? ''
              : '${part[0].toUpperCase()}${part.substring(1)}',
        )
        .join();
  }

  String get factoryName {
    final value = className;
    return value.isEmpty
        ? value
        : '${value[0].toLowerCase()}${value.substring(1)}';
  }
}

/// One `@ZorphyIndex` the create command was asked to scaffold (issue #996).
///
/// [fields] is the ORDERED component list; [unique] is the annotation's
/// tuple-uniqueness flag.
class IndexDefinition {
  final List<String> fields;
  final bool unique;

  const IndexDefinition(this.fields, {this.unique = false});

  /// Parses `field[,field...][:unique]` — the `--index` value.
  static IndexDefinition parse(String raw) {
    var text = raw.trim();
    var unique = false;
    final marker = text.lastIndexOf(':');
    if (marker >= 0 && text.substring(marker + 1).trim() == 'unique') {
      unique = true;
      text = text.substring(0, marker);
    }
    final fields = <String>[
      for (final part in text.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    if (fields.isEmpty) {
      throw ArgumentError(
        'Invalid --index "$raw": name at least one field '
        '(e.g. --index sellerId,channel or --index sellerId,sku:unique).',
      );
    }
    final seen = <String>{};
    for (final field in fields) {
      if (!seen.add(field)) {
        throw ArgumentError(
          'Duplicate --index component "$field" in "$raw" — declare each '
          'component once.',
        );
      }
    }
    return IndexDefinition(fields, unique: unique);
  }

  @override
  String toString() => '${fields.join(',')}${unique ? ':unique' : ''}';
}

/// Configuration for entity creation
class EntityConfig {
  final String name;
  final String? outputDir;
  final String? packageName;
  final List<FieldDefinition> fields;
  final bool generateJson;
  final bool generateCopyWithFn;
  final bool generateCompareTo;
  final bool isSealed;
  final bool isNonSealed;
  final bool generateFilter;
  final String? extendsInterface;
  final List<String> explicitSubtypes;
  final bool generateSubtypes;
  final bool dryRun;
  final bool prefixNested;

  /// The semantic kind of this class — [ZorphyKind.entity] (default) or
  /// [ZorphyKind.valueObject]. Retained for source compatibility; new callers
  /// should set [archetype].
  final ZorphyKind kind;

  /// The explicit v3 archetype. When null, the legacy [kind]/[isSealed]
  /// inputs are lowered for source compatibility.
  final ZorphyArchetype? archetype;

  /// Principal-key field(s) for an entity archetype (defaults to `id`).
  ///
  /// The RAW `--principal-key` value: one field name, or a comma-separated
  /// ORDERED list (`sellerId,sku`) naming a composite identity. Read
  /// [principalKeyFields] rather than splitting it by hand.
  final String principalKey;

  /// The ordered principal-key components of [principalKey].
  ///
  /// `--principal-key id` is `['id']`; `--principal-key sellerId,sku` is
  /// `['sellerId', 'sku']` — the declaration order is the identity order, so it
  /// is preserved verbatim. Blank components are dropped, so a trailing comma
  /// is not an identity component (issue #843).
  ///
  /// A REPEATED component is a declaration mistake, not a longer identity:
  /// `encodeKey` would emit one map entry for it while `principalKeyFields`
  /// listed it twice and `keyDigest` folded it twice, so the descriptor
  /// disagreed with itself. It is rejected here, at the one place every
  /// consumer reads the list.
  List<String> get principalKeyFields {
    final fields = <String>[
      for (final part in principalKey.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    final seen = <String>{};
    for (final field in fields) {
      if (!seen.add(field)) {
        throw ArgumentError(
          'Duplicate principal key component "$field" in '
          '"$principalKey" — declare each component once.',
        );
      }
    }
    return List.unmodifiable(fields);
  }

  /// Required replay-safety decision for an intent archetype.
  final bool? replaySafe;

  /// Inline variants emitted for a union archetype.
  final List<UnionVariantDefinition> variants;

  /// The indexes to declare with `@ZorphyIndex` on an entity scaffold, in
  /// declaration order (issue #996).
  final List<IndexDefinition> indexes;

  ZorphyArchetype get effectiveArchetype {
    if (archetype != null) return archetype!;
    if (isSealed) return ZorphyArchetype.union;
    return kind == ZorphyKind.entity
        ? ZorphyArchetype.entity
        : ZorphyArchetype.value;
  }

  /// Custom JSON key used for polymorphic type dispatch in `fromJson`
  /// and `toJson`. When null, defaults to `'__typename'`.
  /// Only meaningful on the **base** class.
  final String? typeKey;

  /// Custom wire value for this subtype in the base class's polymorphic
  /// JSON dispatch. When null, the clean class name is used.
  /// Only meaningful on **subtype** classes.
  final String? subtypeWireValue;

  /// Static class members in "name:type:value" format.
  /// Emitted as `static final TYPE NAME = VALUE;` in the generated class.
  final List<String> staticMembers;

  /// Generic type-parameter names on the entity, in declaration order
  /// (issue #1503). Emitted as `class $Name<T, U>` (and on variants/subtypes
  /// that compose off a generic root) by the template generator. Empty — the
  /// default — keeps every scaffold byte-identical to the non-generic form.
  final List<String> typeParams;

  const EntityConfig({
    required this.name,
    this.outputDir,
    this.packageName,
    this.fields = const [],
    this.generateJson = true,
    this.generateCopyWithFn = false,
    this.generateCompareTo = true,
    this.isSealed = false,
    this.isNonSealed = false,
    this.generateFilter = false,
    this.extendsInterface,
    this.explicitSubtypes = const [],
    this.generateSubtypes = false,
    this.dryRun = false,
    this.prefixNested = true,
    this.kind = ZorphyKind.entity,
    this.archetype,
    this.principalKey = 'id',
    this.replaySafe,
    this.variants = const [],
    this.indexes = const [],
    this.typeKey,
    this.subtypeWireValue,
    this.staticMembers = const [],
    this.typeParams = const [],
  });

  String get defaultOutputDir => 'lib/src/domain/entities';

  String get className {
    final n = name.replaceAll('\$', '');
    final parts = n.split(RegExp(r'[_\s\-]+'));
    return parts
        .map((part) {
          if (part.isEmpty) return '';
          return part[0].toUpperCase() + part.substring(1);
        })
        .join('');
  }

  String get snakeName {
    final camel = className;
    return camel.replaceAllMapped(RegExp(r'[A-Z]'), (match) {
      final char = match.group(0)!;
      final index = match.start;
      return (index == 0) ? char.toLowerCase() : '_${char.toLowerCase()}';
    });
  }

  EntityConfig copyWith({
    String? name,
    String? outputDir,
    String? packageName,
    List<FieldDefinition>? fields,
    bool? generateJson,
    bool? generateCopyWithFn,
    bool? generateCompareTo,
    bool? isSealed,
    bool? isNonSealed,
    bool? generateFilter,
    String? extendsInterface,
    List<String>? explicitSubtypes,
    bool? generateSubtypes,
    bool? dryRun,
    bool? prefixNested,
    ZorphyKind? kind,
    ZorphyArchetype? archetype,
    String? principalKey,
    bool? replaySafe,
    List<UnionVariantDefinition>? variants,
    List<IndexDefinition>? indexes,
    String? typeKey,
    String? subtypeWireValue,
    List<String>? staticMembers,
    List<String>? typeParams,
  }) {
    return EntityConfig(
      name: name ?? this.name,
      outputDir: outputDir ?? this.outputDir,
      packageName: packageName ?? this.packageName,
      fields: fields ?? this.fields,
      generateJson: generateJson ?? this.generateJson,
      generateCopyWithFn: generateCopyWithFn ?? this.generateCopyWithFn,
      generateCompareTo: generateCompareTo ?? this.generateCompareTo,
      isSealed: isSealed ?? this.isSealed,
      isNonSealed: isNonSealed ?? this.isNonSealed,
      generateFilter: generateFilter ?? this.generateFilter,
      extendsInterface: extendsInterface ?? this.extendsInterface,
      explicitSubtypes: explicitSubtypes ?? this.explicitSubtypes,
      generateSubtypes: generateSubtypes ?? this.generateSubtypes,
      dryRun: dryRun ?? this.dryRun,
      prefixNested: prefixNested ?? this.prefixNested,
      kind: kind ?? this.kind,
      archetype: archetype ?? this.archetype,
      principalKey: principalKey ?? this.principalKey,
      replaySafe: replaySafe ?? this.replaySafe,
      variants: variants ?? this.variants,
      indexes: indexes ?? this.indexes,
      typeKey: typeKey ?? this.typeKey,
      subtypeWireValue: subtypeWireValue ?? this.subtypeWireValue,
      staticMembers: staticMembers ?? this.staticMembers,
      typeParams: typeParams ?? this.typeParams,
    );
  }
}

/// Field definition for an entity
class FieldDefinition {
  final String name;
  final String type;
  final bool nullable;

  /// Optional JSON wire name for the field, when it differs from the Dart
  /// [name]. Needed for GraphQL fields whose wire name is a Dart-reserved
  /// keyword (`in`, `required`) or that legitimately differ on the wire
  /// (Vendure's `_and` / `_or` filter operators). When set, the generated
  /// source getter carries `@ZorphyField(wireName: '<jsonName>')`, which the
  /// zorphy builder already propagates into the concrete class and wire codecs.
  /// (`@JsonKey(name: …)` stays recognized on input for compatibility, but is
  /// never emitted: layer 0 does not re-export it since 3.9.0, #1027.)
  final String? jsonName;

  /// True when the type was written with the `!` prefix (e.g. `url:!WebUri?`),
  /// marking it as EXTERNAL — a type that lives outside the entity tree
  /// (plugin wrappers like `WebUri`, SDK classes, ...). External types are
  /// kept as-is: no `$` prefix is added by `FieldNormalizer`, no entity/enum
  /// import is resolved by `ImportResolver`, and on-disk validation is
  /// skipped. The user is responsible for importing the type in the
  /// generated entity source.
  final bool isExternal;

  const FieldDefinition({
    required this.name,
    required this.type,
    this.nullable = false,
    this.jsonName,
    this.isExternal = false,
  });

  String get fullType => nullable && !type.endsWith('?') ? '$type?' : type;

  /// Parses a field definition in one of three forms:
  ///
  /// - `name:type` (e.g. `id:String`, `note:String?`, `countries:List<Country>`)
  /// - `name:!type` (e.g. `url:!WebUri?`) — external (non-entity, non-enum)
  ///   type, kept as-is with no `$` prefix, no import resolution, no
  ///   on-disk validation (see [isExternal]).
  /// - `name:type:json=<wireName>` (e.g. `in_:String:json=in`,
  ///   `and:ProductFilterParameter:json=_and`)
  factory FieldDefinition.parse(String definition) {
    final parts = definition.split(':');
    if (parts.length < 2 || parts.length > 3) {
      throw ArgumentError(
        'Invalid field format: "$definition". '
        'Expected "name:type" or "name:type:json=<wireName>"',
      );
    }
    final fieldName = parts[0].trim();
    var fieldType = parts[1].trim();
    final isExternal = fieldType.startsWith('!');
    if (isExternal) {
      fieldType = fieldType.substring(1);
      if (fieldType.isEmpty) {
        throw ArgumentError(
          'Invalid field format: "$definition". '
          'The "!" prefix requires a type name after it.',
        );
      }
    }
    final isNullable = fieldType.endsWith('?');
    if (isNullable) {
      fieldType = fieldType.substring(0, fieldType.length - 1);
    }
    String? jsonName;
    if (parts.length == 3) {
      final meta = parts[2].trim();
      const prefix = 'json=';
      if (!meta.startsWith(prefix)) {
        throw ArgumentError(
          'Invalid field meta: "$meta". Expected "json=<wireName>"',
        );
      }
      jsonName = meta.substring(prefix.length).trim();
      if (jsonName.isEmpty) {
        throw ArgumentError(
          'Invalid field meta: "$meta". "json=" requires a wire name',
        );
      }
    }
    return FieldDefinition(
      name: fieldName,
      type: fieldType,
      nullable: isNullable,
      jsonName: jsonName,
      isExternal: isExternal,
    );
  }

  FieldDefinition copyWith({
    String? name,
    String? type,
    bool? nullable,
    String? jsonName,
    bool? isExternal,
  }) {
    return FieldDefinition(
      name: name ?? this.name,
      type: type ?? this.type,
      nullable: nullable ?? this.nullable,
      jsonName: jsonName ?? this.jsonName,
      isExternal: isExternal ?? this.isExternal,
    );
  }
}

/// Result of entity creation
class EntityResult {
  final String className;
  final String filePath;
  final String content;
  final List<String> imports;
  final List<FieldDefinition> fields;
  final bool created;
  final String? error;

  /// Stack trace captured when an unexpected error is caught, or null on
  /// success / handled typed failures (issue #383).
  final String? stackTrace;

  const EntityResult({
    required this.className,
    required this.filePath,
    required this.content,
    this.imports = const [],
    this.fields = const [],
    this.created = true,
    this.error,
    this.stackTrace,
  });

  const EntityResult.failure(this.error, {this.stackTrace})
    : className = '',
      filePath = '',
      content = '',
      imports = const [],
      fields = const [],
      created = false;

  bool get isSuccess => error == null && created;
}

/// Configuration for enum creation
class EnumConfig {
  final String name;
  final String? outputDir;
  final List<String> values;
  final bool dryRun;

  const EnumConfig({
    required this.name,
    this.outputDir,
    this.values = const [],
    this.dryRun = false,
  });

  String get defaultOutputDir => 'lib/src/domain/entities';

  String get className {
    final n = name.replaceAll('\$', '');
    final parts = n.split(RegExp(r'[_\s\-]+'));
    return parts
        .map((part) {
          if (part.isEmpty) return '';
          return part[0].toUpperCase() + part.substring(1);
        })
        .join('');
  }

  String get snakeName {
    final camel = className;
    return camel.replaceAllMapped(RegExp(r'[A-Z]'), (match) {
      final char = match.group(0)!;
      final index = match.start;
      return (index == 0) ? char.toLowerCase() : '_${char.toLowerCase()}';
    });
  }
}

/// Result of enum creation
class EnumResult {
  final String enumName;
  final String filePath;
  final String content;
  final bool created;
  final String? error;

  /// Stack trace captured when an unexpected error is caught, or null on
  /// success / handled typed failures (issue #383).
  final String? stackTrace;

  const EnumResult({
    required this.enumName,
    required this.filePath,
    required this.content,
    this.created = true,
    this.error,
    this.stackTrace,
  });

  const EnumResult.failure(this.error, {this.stackTrace})
    : enumName = '',
      filePath = '',
      content = '',
      created = false;

  bool get isSuccess => error == null && created;
}
