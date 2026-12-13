/// Preset/example type fitting and literal rendering.
///
/// Part of `mock_fixture_emitter.dart`; see the facade for the emitter.
part of '../mock_fixture_emitter.dart';

/// Whether the reserved [preset] can seed a field declared as [type].
///
/// The presets name a SHAPE with a fixed literal kind — an address, an id, a
/// URL and a monetary amount are all text except the price — so a preset on
/// a field of another kind would emit a literal the constructor rejects.
/// `url` is `String`-only: a `Uri` field would need a `Uri.parse(...)`
/// expression this emitter does not build, so the type default (which is
/// `null` for `Uri`, i.e. skipped) is the honest answer.
bool _presetFitsType(String preset, String type) {
  final bare = _bareType(type);
  return switch (preset) {
    ZorphyMockPresets.email ||
    ZorphyMockPresets.uuid ||
    ZorphyMockPresets.url => bare == 'String',
    ZorphyMockPresets.price => bare == 'num' || bare == 'double',
    _ => false,
  };
}

/// Whether a `@ZorphyMock(example: …)` literal can seed a field declared as
/// [type].
///
/// The check is on the literal's runtime KIND against the declared type, and
/// it recurses into a collection so a `List<String>` example is not emitted
/// into a `Set<int>` field. Three rules added with the empty-collection
/// fallback (#285 review):
/// * a `null` example fits only a NULLABLE declared type — the old early
///   `return true` let `{'first': null}` into a `Map<String, Status>`;
/// * the collection KIND is checked before the elements — an empty `List`
///   cannot seed a `Set` field;
/// * only the OUTER `?` is stripped, so inner element nullability survives
///   the recursion and `Map<String, Status?>` still accepts a null value.
bool _exampleFitsType(Object? example, String type) {
  final trimmed = type.trim();
  final acceptsNull = trimmed.endsWith('?');
  if (example == null) return acceptsNull;
  final structural = acceptsNull
      ? trimmed.substring(0, trimmed.length - 1).trim()
      : trimmed;
  final bare = _bareType(structural);
  if (bare.startsWith('List<') || bare.startsWith('Set<')) {
    final isList = bare.startsWith('List<');
    if (isList ? example is! List : example is! Set) return false;
    final element = structural.substring(
      structural.indexOf('<') + 1,
      structural.length - 1,
    );
    final items = isList ? example as List : example as Set;
    return items.every((item) => _exampleFitsType(item, element));
  }
  if (bare.startsWith('Map<')) {
    if (example is! Map) return false;
    final args = structural.substring('Map<'.length, structural.length - 1);
    final comma = _topLevelComma(args);
    if (comma <= 0) return false;
    final keyType = args.substring(0, comma).trim();
    final valueType = args.substring(comma + 1).trim();
    return example.entries.every(
      (entry) =>
          _exampleFitsType(entry.key, keyType) &&
          _exampleFitsType(entry.value, valueType),
    );
  }
  return switch (bare) {
    'String' => example is String,
    'int' => example is int,
    'num' || 'double' => example is num,
    'bool' => example is bool,
    _ => false,
  };
}

/// [type] with its nullability marker and any surrounding whitespace gone.
String _bareType(String type) => type.trim().replaceAll('?', '').trim();

extension _MockTypeFit on MockFixtureEmitter {
  /// The literal for a `@ZorphyMock(example: …)` hint, element-wise for a
  /// collection so it types against the field it seeds.
  ///
  /// Collection literals recurse: once a nullable collection field reaches the
  /// hint path through the empty-collection fallback, an `example: [[]]` on a
  /// `List<List<Status>>` must stay a nested list instead of having its inner
  /// list passed to [_scalarLiteral] and rendered as `'[]'` (#285 review).
  /// A map key keeps its own Dart type rather than being stringified:
  /// `Map<int, int>` with an example `{1: 10}` must render `{1: 10}`, not the
  /// `Map<String, int>`-shaped `{'1': 10}`.
  Expression _exampleLiteral(Object? example) {
    if (example is List) {
      return literalList(example.map(_exampleLiteral));
    }
    if (example is Set) {
      return literalSet(example.map(_exampleLiteral));
    }
    if (example is Map) {
      return literalMap({
        for (final entry in example.entries)
          _exampleLiteral(entry.key): _exampleLiteral(entry.value),
      });
    }
    return _scalarLiteral(example);
  }

  Expression _scalarLiteral(Object? value) {
    if (value == null) return literalNull;
    if (value is String) return _stringLiteral(value);
    if (value is num) return literalNum(value);
    if (value is bool) return literalBool(value);
    return _stringLiteral(value.toString());
  }

  /// A string literal that evaluates back to exactly [value].
  ///
  /// `literalString` escapes quotes and newlines only, so an unescaped `$`
  /// reads back as an interpolation and a `\` escapes its neighbour
  /// (arrrrny/zorphy#1077 review). `raw: true` asks code_builder for its full
  /// escaping, which picks a raw literal wherever it can; it is requested
  /// only for the characters plain escaping gets wrong, so an ordinary
  /// string stays a plain literal.
  static Expression _stringLiteral(String value) =>
      literalString(value, raw: value.contains(r'$') || value.contains(r'\'));

  /// The reserved preset's literal for [field].
  ///
  /// Only the two name-derived presets vary by field; the other two are
  /// constants because the shape they name has one canonical example.
  Expression _presetLiteral(String preset, ZorphyFieldIr field) {
    final fieldSlug = MockFixtureEmitter.slug(field.name);
    return switch (preset) {
      ZorphyMockPresets.email => literalString('$fieldSlug@example.com'),
      ZorphyMockPresets.uuid => literalString(uuidSeed(fieldSlug, 0)),
      ZorphyMockPresets.price => literalNum(defaultMockPrice),
      ZorphyMockPresets.url => literalString('https://example.com/$fieldSlug'),
      _ => literalNum(0),
    };
  }
}
