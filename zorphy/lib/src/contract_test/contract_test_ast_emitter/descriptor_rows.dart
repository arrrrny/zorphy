part of '../contract_test_ast_emitter.dart';

/// The key every nested-entry row writes into a map-typed field.
///
/// A plain token on purpose: `ZorphyPatchWire.pointerToken` escapes `~` and
/// `/`, so a key carrying either would pin the escape instead of the join.
const String _mapEntryKey = 'entry';

extension _ContractDescriptorRows on ContractTestAstEmitter {
  /// Rows over the `<Name>Fields` registry.
  ///
  /// Each descriptor must answer with its own `name`, `jsonKey` and `pointer`:
  /// a swapped pair, or a `pointer` whose `/` an `arith.div` mutant rewrote,
  /// silently stops `copyWith` and `resolvePath` from addressing the field.
  ///
  /// Order is pinned only at the head (`all.first` — the leaf's own fields come
  /// before its ancestors'). A full-order assertion would need the hierarchy,
  /// which this suite cannot see, and would fail falsely on an inherited field;
  /// membership, length and every per-field value are pinned instead.
  List<Code> _descriptorRows(String cls, ZorphyContractVariantSpec variant) {
    final fields = refer('${cls}Fields');
    final names = variant.fields
        .map((ZorphyContractFieldSpec f) => f.name)
        .toList(growable: false);
    final nameProjection = Method(
      (m) => m
        ..lambda = true
        ..requiredParameters.add(Parameter((p) => p..name = 'f'))
        ..body = refer('f').property('name').code,
    ).closure;

    return <Code>[
      for (final field in variant.fields) ...<Code>[
        _expect(
          fields.property(field.name).property('name'),
          refer('equals').call(<Expression>[_string(field.name)]),
        ),
        _expect(
          fields.property(field.name).property('jsonKey'),
          refer('equals').call(<Expression>[_string(field.wireKey)]),
        ),
        _expect(
          fields.property(field.name).property('pointer'),
          refer('equals').call(<Expression>[_string(field.pointerPath)]),
        ),
      ],
      _expect(
        fields.property('all').property('length'),
        literalNum(names.length),
      ),
      _expect(
        fields.property('all').property('first').property('name'),
        refer('equals').call(<Expression>[_string(names.first)]),
      ),
      _expect(
        fields
            .property('all')
            .property('map')
            .call(<Expression>[nameProjection])
            .property('toSet')
            .call(const <Expression>[]),
        refer('equals').call(<Expression>[
          literalSet(names.map<Expression>(_string).toSet(), refer('String')),
        ]),
      ),
    ];
  }

  /// Rows over the `<Name>MockData` seeder.
  ///
  /// `single({seed})` must be a pure function of the seed and `list({count})`
  /// must be exactly `single(seed: index)` for each index — a `count` that is
  /// ignored, an off-by-one index, or a seed that is dropped are all visible
  /// here. The seeded *values* are not asserted: their offsets are a generator
  /// internal (a name-derived constant), so pinning them would duplicate that
  /// formula instead of testing it. Where a scalar field is seeded from the
  /// seed at all, two seeds must differ.
  List<Code> _mockRows(String cls, ZorphyContractVariantSpec variant) {
    final mock = refer('${cls}MockData');
    Expression single(int seed) => mock.property('single').call(
      const <Expression>[],
      <String, Expression>{'seed': literalNum(seed)},
    );

    final variesBySeed = variant.fields.any(
      (ZorphyContractFieldSpec f) =>
          f.typeKind == ContractFieldTypeKind.string ||
          f.typeKind == ContractFieldTypeKind.int ||
          f.typeKind == ContractFieldTypeKind.double ||
          f.typeKind == ContractFieldTypeKind.num ||
          (f.typeKind == ContractFieldTypeKind.enumType &&
              f.enumValues.length > 1),
    );

    return <Code>[
      declareFinal('seededOnce').assign(single(3)).statement,
      _expect(
        refer('seededOnce'),
        refer('equals').call(<Expression>[single(3)]),
      ),
      declareFinal('seededList')
          .assign(
            mock.property('list').call(
              const <Expression>[],
              <String, Expression>{'count': literalNum(4)},
            ),
          )
          .statement,
      _expect(refer('seededList').property('length'), literalNum(4)),
      for (var i = 0; i < 4; i++)
        _expect(
          refer('seededList')
              .property('elementAt')
              .call(<Expression>[literalNum(i)]),
          refer('equals').call(<Expression>[single(i)]),
        ),
      if (variesBySeed)
        _expect(
          single(3),
          refer('isNot').call(<Expression>[
            refer('equals').call(<Expression>[single(9)]),
          ]),
        ),
    ];
  }

  /// `<String, Object?>{}` — a wire no required field can satisfy.
  ///
  /// A literal, not `Map<String, Object?>()`: the constructor form trips
  /// `prefer_collection_literals` in the consumer's gate.
  Expression _emptyWireMap() => literalMap(
    const <Object, Object>{},
    refer('String'),
    TypeReference(
      (o) => o
        ..symbol = 'Object'
        ..isNullable = true,
    ),
  );

  /// One bad-entry row per `Map<String, V>` field whose entries the generated
  /// boundary can actually reject.
  ///
  /// The flat boundary row writes the bad value AT the field, so it pins
  /// `/field` and nothing deeper: the entry path a corrupt entry reports
  /// (`path + '/' + pointerToken(entry.key)`) is a separate construction, and a
  /// mutant that drops the key still reports `/field` — every flat assertion
  /// passes. These rows are that missing assertion.
  List<Code> _mapEntryRows(String cls, ZorphyContractVariantSpec variant) {
    final fields = <ZorphyContractFieldSpec>[
      for (final field in variant.fields)
        if (_entryIsRejectable(field)) field,
    ];
    if (fields.isEmpty) return const <Code>[];

    return <Code>[
      declareFinal('baseline')
          .assign(_samples.buildFromTrusted(variant, useMutated: false))
          .statement,
      declareFinal('validWire')
          .assign(
            refer('baseline').property('toWire').call(const <Expression>[]),
          )
          .statement,
      for (var i = 0; i < fields.length; i++)
        ..._boundaryErrRows(
          targetClass: cls,
          resultVar: 'badEntry$i',
          wireVar: 'validWire',
          setKey: fields[i].wireKey,
          setValue: _badEntryMap(),
          expectedPath: '${fields[i].pointerPath}/$_mapEntryKey',
        ),
    ];
  }

  /// `true` when a value the wire cannot satisfy is guaranteed to be rejected
  /// per entry, so the entry path is observable at all.
  ///
  /// A `Map<String, Object?>` decodes each entry through `_boundaryAs<Object?>`,
  /// which accepts every value including `null`, so a row over it could never
  /// fail: the flat row stays the only honest assertion for that field.
  bool _entryIsRejectable(ZorphyContractFieldSpec field) {
    if (field.typeKind != ContractFieldTypeKind.map) return false;
    final key = field.keyType;
    if (key != null && key.typeKind != ContractFieldTypeKind.string) {
      return false;
    }
    final value = field.elementType;
    return value != null && value.typeKind != ContractFieldTypeKind.object;
  }

  /// `<String, Object?>{'entry': Object()}` — a map whose only entry holds a
  /// value no generated entry decode accepts. (`_boundaryAs<T>`,
  /// `_boundaryDateTime` and `enumByName` are all entry decodes, and only the
  /// first is an `is` test, so "reified `is` test" would understate it.)
  Expression _badEntryMap() => literalMap(
    <Object?, Object?>{
      _mapEntryKey: refer('Object').newInstance(const <Expression>[]),
    },
    refer('String'),
    TypeReference(
      (o) => o
        ..symbol = 'Object'
        ..isNullable = true,
    ),
  );
}

extension _ContractIntentRows on ContractTestAstEmitter {
  /// Intent rows: assert the declared `replaySafe` and that the generated
  /// `intentDigest()` equals the canonical computation over the digest field
  /// set, keyed by wire name with wire values — the same map the generated
  /// `intentDigest()` builds (digest fields, `wireName ?? name` keys, encoder
  /// values), so a mutant on either side fails here.
  ///
  /// The digest set is filtered by the same predicate the generated digest
  /// uses (PR #1472 finding): an ignored or `includeInDigest: false` field
  /// never participates, and a declared `identity` allowlist narrows the
  /// rest — mirroring `ZorphyNodeDigest.digests`.
  List<Code> _intentRows(
    ZorphyContractSpec spec,
    ZorphyContractVariantSpec variant,
  ) {
    final name = spec.intentName ?? spec.archetypeName;
    final digestFields = variant.fields
        .where(
          (f) =>
              !f.isIgnored &&
              f.includeInDigest &&
              (spec.digestFieldNames.isEmpty ||
                  spec.digestFieldNames.contains(f.name)),
        )
        .toList(growable: false);
    final entries = <Object, Object>{
      for (final f in digestFields)
        f.wireKey: refer('baseline')
            .property('toWire')
            .call(const <Expression>[])
            .index(_string(f.wireKey)),
    };
    return <Code>[
      declareFinal('baseline')
          .assign(_samples.buildFromTrusted(variant, useMutated: false))
          .statement,
      _expect(
        refer('baseline').property('replaySafe'),
        refer('equals').call([literalBool(spec.replaySafe ?? false)]),
      ),
      _expect(
        refer('baseline').property('intentDigest').call(const <Expression>[]),
        refer('equals').call([
          refer('ZorphyIntentDigest').property('compute').call(<Expression>[
            literalString(name),
            literalMap(
              entries,
              refer('String'),
              TypeReference(
                (o) => o
                  ..symbol = 'Object'
                  ..isNullable = true,
              ),
            ),
          ]),
        ]),
      ),
    ];
  }
}
