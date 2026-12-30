/// Default and structured seed derivation.
///
/// Part of `mock_fixture_emitter.dart`; see the facade for the emitter.
part of '../mock_fixture_emitter.dart';

extension _MockDefaultSeeds on MockFixtureEmitter {
  /// The type-derived default seed for [field], or `null` when the type has no
  /// honest seed.
  ///
  /// Total over the seeder's surface — `String`, `int`/`num`, `double`, `bool`,
  /// `DateTime`, `Duration`, `Uint8List`, `Uri`, a nested `$`-declared
  /// contract, and a `List`/`Set`/`Map` of those — and `null` everywhere else
  /// (a type variable). The callers decide what to do with a `null` (see the
  /// seedability note on the library).
  ///
  /// A nested `$`-contract is the ONE entry whose value can still be `null` at
  /// RUNTIME, and only through `maybeSingle`: the nested node's own seeder
  /// decides, so its refusal — a required `Uri`, a generic contract, a chain
  /// that hit [_maxNestedSeedDepth] — becomes an omission here instead of a
  /// throw. A REQUIRED carrier cannot omit the field, so it calls `single()`
  /// and lets the refusal through; that is the one shape where a nested node's
  /// unseedability is the caller's problem.
  Expression? _defaultSeedValue(
    ZorphyFieldIr field,
    Expression seed, {
    bool unique = false,
    String depthExpression = 'depth + 1',
  }) {
    final bare = _bareType(field.type);

    // An enum field seeds by INDEX (issue #313's v2-parity directive):
    // `EnumType.values[seed % EnumType.values.length]` cycles through every
    // member across `list(count:)`, so a `count >= values.length` exercises
    // every case and `corruptMaps()` fuzzes every branch. The leading
    // `EnumType.values` reference is the declared type — always valid, never
    // guessed. This check comes BEFORE the contract one: the contract set is
    // name-based, so an unrelated imported node that shares the enum's clean
    // name must never reclassify the enum as a `$`-contract (its
    // `<Name>MockData` would return the wrong type).
    if (field.isEnum && field.enumValues.isNotEmpty) {
      return _code('$bare.values[${_render(seed)} % $bare.values.length]');
    }

    // #1451: a field synthesized for a collection KEY carries
    // enumElementTypes but not isEnum/enumValues — seed a bare enum key by
    // INDEX through its declared type's `.values` (the same parity the
    // element path uses), so `Map<MyEnum, V>` no longer seeds empty.
    if (field.enumElementTypes.contains(bare)) {
      return _code('$bare.values[${_render(seed)} % $bare.values.length]');
    }

    // A field typed as another `$`-declared contract seeds by RECURSION into
    // that contract's own `<Name>MockData` (issue #821) — this emitter already
    // emits one per non-generic node. `$X` is the declared contract and `X` the
    // concrete class generated beside it, so the nested mock's `X` return type
    // is assignable to the `$X`-typed field. A type ARGUMENT on the contract
    // (`$Box<int>`) stays unseedable: a generic node is skipped by this
    // emitter, so there is no `BoxMockData` to call.
    if (_isSeedableContract(bare)) {
      return _code(
        field.isNullable
            ? _nestedMaybeCall(bare, seed, depthExpression)
            : _nestedSingleCall(bare, seed, depthExpression),
      );
    }

    return switch (bare) {
      'String' => _stringSeed(field.name, seed),
      'int' || 'num' =>
        unique
            ? _code('${_render(seed)} + ${_stableOffset(field.name)}')
            : _code('${_render(seed)} % 97 + ${_stableOffset(field.name)}'),
      'double' =>
        unique
            ? _code(
                '(${_render(seed)} + ${_stableOffset(field.name)}).toDouble()'
                ' + 0.5',
              )
            : _code(
                '(${_render(seed)} % 97 + ${_stableOffset(field.name)}).toDouble()'
                ' + 0.5',
              ),
      'bool' => _boolSeed(field.name, seed),
      'DateTime' => _code(
        'DateTime.utc(2026, 1, 1).add'
        '(Duration(hours: ${_render(seed)} + ${_stableOffset(field.name)}))',
      ),
      'Duration' => _code(
        'Duration(hours: ${_render(seed)} + ${_stableOffset(field.name)})',
      ),
      // A byte buffer seeds from two bounded bytes: an empty one would leave a
      // base64 round-trip unexercised, and any length is a legal value.
      'Uint8List' => _code(
        'Uint8List.fromList(<int>'
        '[${_render(seed)} % 256, ${_stableOffset(field.name)} % 256])',
      ),
      'Uri' => _code("Uri.parse('https://example.com/\${${_render(seed)}}')"),
      _ => _structuredSeed(
        bare,
        field,
        seed,
        unique: unique,
        depthExpression: depthExpression,
      ),
    };
  }

  /// `'<field>-${seed}'` — the seed a `String` field takes with no hint.
  ///
  /// Interpolated rather than `+`-concatenated, because `String + int` does not
  /// type-check.
  Expression _stringSeed(String fieldName, Expression seed) =>
      _code("'${MockFixtureEmitter.slug(fieldName)}-\${${_render(seed)}}'");

  /// The parity seed for a `bool` field (issue #561).
  ///
  /// An **even** per-field offset carries no parity information —
  /// `(seed + even) % 2 == seed % 2` for every int — so the additive form
  /// leaves `builtin.arith.add` and `builtin.number.negative` as provably
  /// unkillable equivalent mutants. Emit `seed.isEven` there: no additive
  /// constant, no surviving mutant. An **odd** offset does flip parity, so it
  /// stays `(seed + odd) % 2 == 0` — rewriting it to `seed.isEven` would
  /// invert the value.
  Expression _boolSeed(String fieldName, Expression seed) {
    final offset = _stableOffset(fieldName);
    if (offset.isEven) {
      return _code('${_render(seed)}.isEven');
    }
    return _code('(${_render(seed)} + $offset) % 2 == 0');
  }

  /// A seed for a collection, or `null` for any other unrecognized type.
  ///
  /// `List<T>` and `Set<T>` seed one element — the minimum a page or a decoder
  /// can render — and `Map<K, V>` one entry, each only when the element/value
  /// type itself has a seed. Anything else is not seedable (the caller decides
  /// whether the field is merely omitted or blocks the node).
  ///
  /// A nested `$`-contract element or value seeds through `maybeSingle`, and
  /// the literal is NULL-AWARE (`[?…]`, `{?…}`, `{…: ?…}`) so that a `null`
  /// back from it produces the empty collection instead of a `List<$Child?>`
  /// the field would reject — the same empty collection the pre-#821 emitter
  /// answered, which is what keeps a cyclic or unseedable nested node from
  /// blocking its carrier (#284's rule, extended to the nested shape).
  Expression? _structuredSeed(
    String type,
    ZorphyFieldIr field,
    Expression seed, {
    bool unique = false,
    String depthExpression = 'depth + 1',
  }) {
    if (type.startsWith('List<') && type.endsWith('>')) {
      final element = type.substring('List<'.length, type.length - 1);
      if (!_isEnumElement(field, element) && _isSeedableContract(element)) {
        return _code('[?${_nestedMaybeCall(element, seed, depthExpression)}]');
      }
      final seeded = _elementSeed(
        element,
        field,
        seed,
        unique: unique,
        depthExpression: depthExpression,
      );
      // An unseedable element type seeds an EMPTY list rather than blocking
      // the node: an empty list is a valid value, so a variant whose only
      // unseedable field is a `List<...>` stays in the mock rotation instead
      // of throwing UnsupportedError and dropping out of `list()` (#284).
      return seeded == null ? literalList(const []) : literalList([seeded]);
    }
    if (type.startsWith('Set<') && type.endsWith('>')) {
      final element = type.substring('Set<'.length, type.length - 1);
      if (!_isEnumElement(field, element) && _isSeedableContract(element)) {
        return _code('{?${_nestedMaybeCall(element, seed, depthExpression)}}');
      }
      final seeded = _elementSeed(
        element,
        field,
        seed,
        unique: unique,
        depthExpression: depthExpression,
      );
      return seeded == null ? literalSet(const []) : literalSet([seeded]);
    }
    if (type.startsWith('Map<') && type.endsWith('>')) {
      final args = type.substring('Map<'.length, type.length - 1);
      final comma = _topLevelComma(args);
      if (comma > 0) {
        final keyType = args.substring(0, comma).trim();
        final valueType = args.substring(comma + 1).trim();
        // The key keeps its declared type too: a `Map<int, int>` must not be
        // seeded with a `String` key. An unseedable key seeds EMPTY, for the
        // same #284 reason as an unseedable value.
        final key = _defaultSeedValue(
          ZorphyFieldIr(
            name: field.name,
            type: keyType,
            // #1451: carry enumElementTypes so a `Map<MyEnum, V>` KEY seeds by
            // index instead of dropping the enum info and seeding empty.
            enumElementTypes: field.enumElementTypes,
          ),
          seed,
          unique: unique,
          depthExpression: depthExpression,
        );
        if (!_isEnumElement(field, valueType) &&
            _isSeedableContract(valueType) &&
            key != null) {
          return _code(
            '{${_render(key)}: ?${_nestedMaybeCall(valueType, seed, depthExpression)}}',
          );
        }
        final seeded = _elementSeed(
          valueType,
          field,
          seed,
          unique: unique,
          depthExpression: depthExpression,
        );
        // A map with an unseedable value type seeds EMPTY (a valid map) so the
        // variant stays in rotation (#284).
        if (seeded == null) return literalMap(const {});
        if (key == null) return literalMap(const {});
        return literalMap({key: seeded});
      }
    }
    return null;
  }

  /// A seed for one collection element of [type], or `null` when it has none.
  ///
  /// An enum element is seeded by INDEX through its declared type's `values`
  /// (`WireKind.listEnum` / `WireKind.stringKeyEnumMap`, #1025): the element
  /// type came from the collection's type argument, so [ZorphyFieldIr.isEnum]
  /// is false on the synthesized IR and [ZorphyFieldIr.enumElementTypes] is
  /// the only place that fact is recorded. `values[seed % length]` needs no
  /// member list and cycles through every case across `list(count:)`.
  Expression? _elementSeed(
    String type,
    ZorphyFieldIr field,
    Expression seed, {
    bool unique = false,
    String depthExpression = 'depth + 1',
  }) {
    if (field.enumElementTypes.contains(type)) {
      return _code('$type.values[${_render(seed)} % $type.values.length]');
    }
    return _defaultSeedValue(
      ZorphyFieldIr(name: field.name, type: type),
      seed,
      unique: unique,
      depthExpression: depthExpression,
    );
  }
}
