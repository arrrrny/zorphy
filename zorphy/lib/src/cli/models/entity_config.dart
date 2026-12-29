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

  /// Nested component paths for `@ZorphyIndex.path([...])` (issue #1275),
  /// or null when this index is declared over plain component symbols.
  ///
  /// A path index indexes nested `@ZorphyValue` getters without hoisting the
  /// leaf onto the entity; the generator emits
  /// `@ZorphyIndex.path(['current.observedAtMillis'])` instead of the symbol
  /// form `@ZorphyIndex(#component)`.
  final List<String>? paths;

  const IndexDefinition(this.fields, {this.unique = false, this.paths});

  /// An index over nested getter paths: `@ZorphyIndex.path([...])`.
  IndexDefinition.paths(List<String> paths, {this.unique = false})
    : fields = const [],
      paths = List.unmodifiable(paths);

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

  /// Parses a nested-path index — the `--index-path` value:
  /// `path[,path...][:unique]`, e.g.
  /// `--index-path current.observedAtMillis` or
  /// `--index-path a.b,c.d:unique`. Each path is a dot-separated getter
  /// chain on the entity (issue #1275).
  static IndexDefinition parsePaths(String raw) {
    var text = raw.trim();
    var unique = false;
    final marker = text.lastIndexOf(':');
    if (marker >= 0 && text.substring(marker + 1).trim() == 'unique') {
      unique = true;
      text = text.substring(0, marker);
    }
    final paths = <String>[
      for (final part in text.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    if (paths.isEmpty) {
      throw ArgumentError(
        'Invalid --index-path "$raw": name at least one dotted path '
        '(e.g. --index-path current.observedAtMillis).',
      );
    }
    final seen = <String>{};
    for (final path in paths) {
      if (!seen.add(path)) {
        throw ArgumentError(
          'Duplicate --index-path "$path" in "$raw" — declare each path once.',
        );
      }
      for (final component in path.split('.')) {
        if (component.trim().isEmpty) {
          throw ArgumentError(
            'Invalid --index-path "$raw": "$path" has an empty component '
            '(a leading/trailing/double dot).',
          );
        }
      }
    }
    return IndexDefinition.paths(paths, unique: unique);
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

  /// The `discriminator` for the archetype annotation (`kind` default, which
  /// is emitted only when the caller sets it explicitly; issue #1456).
  final String? discriminator;

  /// The `schemaVersion` for `@ZorphyEntity` (1 default, emitted when set).
  final int? schemaVersion;

  /// The `@ZorphyEntity(migrateWireName:)` top-level upcaster Symbol
  /// (`#migrateEntity`), emitted when set (issue #1456).
  final String? migrateWireName;

  /// The `@ZorphyIntent(name:)` durable identity name (issue #1456).
  final String? intentName;

  /// The `@ZorphyIntent(identity:)` durable-identity component field names
  /// (emitted as `#field` symbols), or null for "every digest-included
  /// field participates" (zorphy#1273).
  final List<String>? intentIdentity;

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
    this.discriminator,
    this.schemaVersion,
    this.migrateWireName,
    this.intentName,
    this.intentIdentity,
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
    String? discriminator,
    int? schemaVersion,
    String? migrateWireName,
    String? intentName,
    List<String>? intentIdentity,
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
      discriminator: discriminator ?? this.discriminator,
      schemaVersion: schemaVersion ?? this.schemaVersion,
      migrateWireName: migrateWireName ?? this.migrateWireName,
      intentName: intentName ?? this.intentName,
      intentIdentity: intentIdentity ?? this.intentIdentity,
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

  /// `@ZorphyField(ignore: true)` — the field stays a constructor field and a
  /// patch member but is absent from the wire surface (issue: `ignore` flag).
  final bool ignore;

  /// `@ZorphyField(includeIfNull: …)` — `null` leaves the emitter's existing
  /// rule in place; `false`/`true` force omission / an explicit null key.
  final bool? includeIfNull;

  /// `@ZorphyField(unknownEnumValue: <expr>)` — the tolerant-mode fallback
  /// enum constant (an expression such as `Status.unknown`), emitted verbatim.
  final String? unknownEnumValue;

  /// `@ZorphyField(includeInDigest: false)` — keep the field on the wire but
  /// out of a `@ZorphyIntent`'s identity digest (zorphy#1273). `null` = the
  /// emitter default (`true`).
  final bool? includeInDigest;

  /// `@ZorphyRedacted()` — print `<redacted>` in the generated `toString()`.
  final bool redacted;

  /// `@ZorphyDomainBool()` — a genuine domain boolean, exempt from the
  /// no-boolean-flags lint.
  final bool domainBool;

  /// `@ZorphyMock(preset: …)` — a named mock-data seed hint.
  final String? mockPreset;

  /// `@ZorphyMock(example: <expr>)` — a literal seed used when no preset
  /// matches; emitted verbatim as a Dart expression.
  final String? mockExample;

  const FieldDefinition({
    required this.name,
    required this.type,
    this.nullable = false,
    this.jsonName,
    this.isExternal = false,
    this.ignore = false,
    this.includeIfNull,
    this.unknownEnumValue,
    this.includeInDigest,
    this.redacted = false,
    this.domainBool = false,
    this.mockPreset,
    this.mockExample,
  });

  String get fullType => nullable && !type.endsWith('?') ? '$type?' : type;

  /// Whether any `@ZorphyField` flag is set, i.e. the getter needs the
  /// annotation at all (the defaults emit nothing).
  bool get hasZorphyFieldFlags =>
      jsonName != null ||
      ignore ||
      includeIfNull != null ||
      unknownEnumValue != null ||
      includeInDigest != null;

  /// Whether any field-level annotation beyond `@ZorphyField` is set.
  bool get hasExtraAnnotations =>
      redacted || domainBool || mockPreset != null || mockExample != null;

  /// Parses a field definition:
  ///
  /// - `name:type` (e.g. `id:String`, `note:String?`, `countries:List<Country>`)
  /// - `name:!type` (e.g. `url:!WebUri?`) — external (non-entity, non-enum)
  ///   type, kept as-is with no `$` prefix, no import resolution, no
  ///   on-disk validation (see [isExternal]).
  /// - `name:type[:<meta>]` where [meta] is a semicolon-separated list
  ///   (`;`, not `,` — the `--field` list itself is comma-separated, so the
  ///   meta must use a different separator) of `@ZorphyField` /
  ///   field-annotation tokens:
  ///   `json=<wire>`, `ignore`, `includeIfNull=true|false`,
  ///   `unknownEnumValue=<expr>`, `includeInDigest=true|false`, `redacted`,
  ///   `domainBool`, `mock=<preset>`, `mockExample=<expr>` — e.g.
  ///   `ssn:String:json=ssn;redacted` or
  ///   `active:bool:domainBool;includeInDigest=false`.
  ///
  /// The type is never split on `:` (generics, records and function types
  /// carry none), so the meta is always the third colon-separated part.
  factory FieldDefinition.parse(String definition) {
    // Split only the name/type separators (the first two colons). The meta is
    // everything after the second colon and may itself contain colons —
    // mockExample URLs / map literals — which the old full split() chopped
    // apart and rejected (review of #1497, finding #17).
    final firstColon = definition.indexOf(':');
    if (firstColon < 0) {
      throw ArgumentError(
        'Invalid field format: "$definition". '
        'Expected "name:type" or "name:type:<meta>" where meta is a '
        'semicolon-separated list of json=<wire>, ignore, '
        'includeIfNull=true|false, unknownEnumValue=<expr>, '
        'includeInDigest=true|false, redacted, domainBool, mock=<preset>, '
        'mockExample=<expr>',
      );
    }
    final fieldName = definition.substring(0, firstColon).trim();
    final remainder = definition.substring(firstColon + 1);
    final secondColon = remainder.indexOf(':');
    String fieldType;
    final String? meta;
    if (secondColon < 0) {
      fieldType = remainder;
      meta = null;
    } else {
      fieldType = remainder.substring(0, secondColon);
      meta = remainder.substring(secondColon + 1);
    }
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

    final jsonName = <String>[];
    var ignore = false;
    var redacted = false;
    var domainBool = false;
    bool? includeIfNullRaw;
    String? unknownEnumValueRaw;
    bool? includeInDigestRaw;
    String? mockPresetRaw;
    String? mockExampleRaw;

    if (meta != null) {
      final metaTrimmed = meta.trim();
      if (metaTrimmed.isEmpty) {
        throw ArgumentError(
          'Invalid field meta: "$metaTrimmed". Expected a meta token such as '
          'json=<wire> or ignore',
        );
      }
      for (final rawToken in metaTrimmed.split(';')) {
        final token = rawToken.trim();
        if (token.isEmpty) continue;
        if (_hasStructuralComma(token)) {
          throw ArgumentError(
            'Invalid field meta: "$token" in "$definition". Meta tokens are '
            'semicolon-separated and may not contain a comma; split the '
            '--field list at the CLI level instead.',
          );
        }
        if (token == 'ignore') {
          ignore = true;
        } else if (token == 'redacted') {
          redacted = true;
        } else if (token == 'domainBool') {
          domainBool = true;
        } else if (token.startsWith('json=')) {
          final wire = token.substring('json='.length).trim();
          if (wire.isEmpty) {
            throw ArgumentError(
              'Invalid field meta: "$token". "json=" requires a wire name',
            );
          }
          if (jsonName.isNotEmpty) {
            throw ArgumentError(
              'Invalid field meta: "$definition". "json=" may be given once.',
            );
          }
          jsonName.add(wire);
        } else if (token.startsWith('includeIfNull=')) {
          includeIfNullRaw = _parseBoolMeta(token, definition);
        } else if (token.startsWith('includeInDigest=')) {
          includeInDigestRaw = _parseBoolMeta(token, definition);
        } else if (token.startsWith('unknownEnumValue=')) {
          unknownEnumValueRaw = token
              .substring('unknownEnumValue='.length)
              .trim();
          if (unknownEnumValueRaw.isEmpty) {
            throw ArgumentError(
              'Invalid field meta: "$token". "unknownEnumValue=" requires '
              'an enum constant expression',
            );
          }
        } else if (token.startsWith('mock=')) {
          mockPresetRaw = token.substring('mock='.length).trim();
          if (mockPresetRaw.isEmpty) {
            throw ArgumentError(
              'Invalid field meta: "$token". "mock=" requires a preset name',
            );
          }
        } else if (token.startsWith('mockExample=')) {
          mockExampleRaw = token.substring('mockExample='.length).trim();
          if (mockExampleRaw.isEmpty) {
            throw ArgumentError(
              'Invalid field meta: "$token". "mockExample=" requires an '
              'expression',
            );
          }
        } else {
          throw ArgumentError(
            'Invalid field meta: "$token" in "$definition". Unknown token — '
            'expected json=<wire>, ignore, includeIfNull=true|false, '
            'unknownEnumValue=<expr>, includeInDigest=true|false, redacted, '
            'domainBool, mock=<preset> or mockExample=<expr> (tokens are '
            'semicolon-separated: "name:type:json=wire;redacted")',
          );
        }
      }
    }

    return FieldDefinition(
      name: fieldName,
      type: fieldType,
      nullable: isNullable,
      jsonName: jsonName.isEmpty ? null : jsonName.single,
      isExternal: isExternal,
      ignore: ignore,
      includeIfNull: includeIfNullRaw,
      unknownEnumValue: unknownEnumValueRaw,
      includeInDigest: includeInDigestRaw,
      redacted: redacted,
      domainBool: domainBool,
      mockPreset: mockPresetRaw,
      mockExample: mockExampleRaw,
    );
  }

  static bool _parseBoolMeta(String token, String definition) {
    final value = token.substring(token.indexOf('=') + 1).trim();
    if (value == 'true') return true;
    if (value == 'false') return false;
    throw ArgumentError(
      'Invalid field meta: "$token" in "$definition". Expected true or false',
    );
  }

  /// Whether [token] holds a comma OUTSIDE a quoted string or a `{}`/`[]`
  /// group — the rejected form (review of #1497: the meta is
  /// semicolon-separated, so a bare comma is a typo). Commas inside a
  /// `mockExample` map literal or quoted URL are part of the value and stay
  /// allowed (finding #17).
  static bool _hasStructuralComma(String token) {
    var inQuote = false;
    var depth = 0;
    for (var i = 0; i < token.length; i++) {
      final c = token[i];
      if (inQuote) {
        if (c == r'\') {
          i++; // skip the escaped char
        } else if (c == '"') {
          inQuote = false;
        }
        continue;
      }
      switch (c) {
        case '"':
          inQuote = true;
        case '{':
        case '[':
          depth++;
        case '}':
        case ']':
          if (depth > 0) depth--;
        case ',':
          if (depth == 0) return true;
      }
    }
    return false;
  }

  FieldDefinition copyWith({
    String? name,
    String? type,
    bool? nullable,
    String? jsonName,
    bool? isExternal,
    bool? ignore,
    bool? includeIfNull,
    String? unknownEnumValue,
    bool? includeInDigest,
    bool? redacted,
    bool? domainBool,
    String? mockPreset,
    String? mockExample,
  }) {
    return FieldDefinition(
      name: name ?? this.name,
      type: type ?? this.type,
      nullable: nullable ?? this.nullable,
      jsonName: jsonName ?? this.jsonName,
      isExternal: isExternal ?? this.isExternal,
      ignore: ignore ?? this.ignore,
      includeIfNull: includeIfNull ?? this.includeIfNull,
      unknownEnumValue: unknownEnumValue ?? this.unknownEnumValue,
      includeInDigest: includeInDigest ?? this.includeInDigest,
      redacted: redacted ?? this.redacted,
      domainBool: domainBool ?? this.domainBool,
      mockPreset: mockPreset ?? this.mockPreset,
      mockExample: mockExample ?? this.mockExample,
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
