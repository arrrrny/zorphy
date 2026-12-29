part of '../entity_config.dart';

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
