part of '../contract_test_ast_emitter.dart';

extension _ContractVariantGroup on ContractTestAstEmitter {
  Code _variantGroup(
    ZorphyContractSpec spec,
    ZorphyContractVariantSpec variant,
  ) {
    final cls = variant.concreteClassName;
    final classRef = refer(cls);

    // A required field whose type the suite cannot synthesize (a plain class
    // the generator does not own) leaves no baseline to construct. Emitting a
    // literal anyway would not compile, so the suite keeps everything that
    // needs no sample: the pointers, and a decode of a wire nothing satisfies.
    //
    // Known gap: a field typed with a class the generator writes into the part
    // (`List<AppFailure>` in `CompositeAbortFailure`) lands here too, because
    // `build_runner`'s resolver does not expose a `build_to: source` part to
    // this builder during the same build. The rows it loses are the value
    // mutations; the pointer and wire-rejection rows still pin the part.
    if (!_samples.canInstantiate(variant)) {
      final firstRequired = variant.fields.firstWhere((f) => !f.isNullable);
      return _group('$cls generated contract', <Code>[
        if (variant.pointerPaths.isNotEmpty)
          _test(
            'resolves every declared JSON pointer',
            _pointerRows(cls, variant.pointerPaths),
          ),
        _test('rejects a wire missing a required field', <Code>[
          declareFinal('emptyWire').assign(_emptyWireMap()).statement,
          ..._boundaryErrRows(
            targetClass: cls,
            resultVar: 'emptyResult',
            wireVar: 'emptyWire',
            expectedPath: firstRequired.pointerPath,
          ),
        ]),
      ]);
    }

    final baseline = _samples.buildFromTrusted(variant, useMutated: false);
    final clone = _samples.buildFromTrusted(variant, useMutated: false);

    final contract = <Code>[
      declareFinal('baseline').assign(baseline).statement,
      declareFinal('clone').assign(clone).statement,
      _expect(
        refer('baseline'),
        refer('equals').call(<Expression>[refer('clone')]),
      ),
      _expect(
        refer('clone'),
        refer('equals').call(<Expression>[refer('baseline')]),
      ),
      _expect(
        refer('baseline').property('hashCode'),
        refer('equals').call(<Expression>[refer('clone').property('hashCode')]),
      ),
      _expect(
        refer('baseline'),
        refer('isNot').call(<Expression>[
          refer('equals').call(<Expression>[
            refer('Object').newInstance(const <Expression>[]),
          ]),
        ]),
      ),
      _expect(
        refer('baseline').property('copyWith').call(const <Expression>[]),
        refer('equals').call(<Expression>[refer('baseline')]),
      ),
      declareFinal('wire')
          .assign(
            refer('baseline').property('toWire').call(const <Expression>[]),
          )
          .statement,
      declareFinal('decoded')
          .assign(
            classRef.property('fromWire').call(<Expression>[_wireCopy('wire')]),
          )
          .statement,
      _expect(refer('decoded').property('isOk'), refer('isTrue')),
      _expect(
        refer('decoded').property('valueOrNull'),
        refer('equals').call(<Expression>[refer('baseline')]),
      ),
      _expect(
        refer('decoded')
            .property('getOrThrow')
            .call(const <Expression>[])
            .property('hashCode'),
        refer('equals')
            .call(<Expression>[refer('baseline').property('hashCode')]),
      ),
      if (variant.hasFromTrusted) ...<Code>[
        // `fromTrusted` must hand back the concrete archetype, never a union
        // base or a nullable wrapper. A bare declaration with no assertion is
        // dead weight — and an `unused_local_variable` error at the gate.
        declareFinal('trusted')
            .assign(
              classRef.newInstanceNamed('fromTrusted', const <Expression>[], {
                for (final f in variant.fields)
                  if (!f.isNullable) f.name: _samples.buildPair(f).baseline,
              }),
            )
            .statement,
        _expect(
          refer('trusted'),
          refer('isA').call(
            const <Expression>[],
            const <String, Expression>{},
            <Reference>[refer(cls)],
          ),
        ),
      ],
      declareFinal('rendered')
          .assign(
            refer('baseline').property('toString').call(const <Expression>[]),
          )
          .statement,
      _expect(
        refer('rendered'),
        refer('contains').call(<Expression>[literalString(cls)]),
      ),
      for (final f in variant.fields)
        _expect(
          refer('rendered'),
          refer('contains').call(<Expression>[literalString(f.name)]),
        ),
    ];

    final groups = <Code>[
      _test(
        'round-trips, compares structurally, and renders every field',
        contract,
      ),
    ];

    if (variant.pointerPaths.isNotEmpty) {
      groups.add(
        _test(
          'resolves every declared JSON pointer',
          _pointerRows(cls, variant.pointerPaths),
        ),
      );
    }

    if (variant.fields.isNotEmpty) {
      final rows = <Code>[
        declareFinal('baseline')
            .assign(_samples.buildFromTrusted(variant, useMutated: false))
            .statement,
      ];
      for (var i = 0; i < variant.fields.length; i++) {
        final field = variant.fields[i];
        // No sample exists for a type the generator does not own, and the
        // boundary rows already cover it: skip rather than emit a bad literal.
        if (!_samples.canSynthesize(field)) continue;
        final mutated = _samples.buildPair(field, salt: i).mutated;
        rows.addAll(<Code>[
          declareFinal('updated$i')
              .assign(
                refer('baseline').property('copyWith').call(
                  const <Expression>[],
                  <String, Expression>{field.name: mutated},
                ),
              )
              .statement,
          _expect(
            refer('updated$i').property(field.name),
            refer('equals').call(<Expression>[mutated]),
          ),
          // A single-case enum (or a record of nothing but those) samples the
          // same value on both sides, so there is no inequality to assert: the
          // copyWith row above still pins that the field round-trips.
          if (_samples.hasDistinctMutatedValue(field)) ...<Code>[
            _expect(
              refer('updated$i'),
              refer('isNot').call(<Expression>[
                refer('equals').call(<Expression>[refer('baseline')]),
              ]),
            ),
            _expect(
              refer('baseline'),
              refer('isNot').call(<Expression>[
                refer('equals').call(<Expression>[refer('updated$i')]),
              ]),
            ),
            _expect(
              refer('updated$i').notEqualTo(refer('baseline')),
              refer('isTrue'),
            ),
            _expect(
              refer('baseline').notEqualTo(refer('updated$i')),
              refer('isTrue'),
            ),
            _expect(
              refer('updated$i').property('hashCode'),
              refer('isNot').call(<Expression>[
                refer('equals')
                    .call(<Expression>[refer('baseline').property('hashCode')]),
              ]),
            ),
          ],
        ]);
        if (field.isNullable && variant.supportsNullableClear) {
          rows.addAll(<Code>[
            declareFinal('cleared$i')
                .assign(
                  refer('updated$i').property('copyWith').call(
                    const <Expression>[],
                    <String, Expression>{field.name: literalNull},
                  ),
                )
                .statement,
            _expect(refer('cleared$i').property(field.name), refer('isNull')),
            _expect(
              refer('cleared$i').notEqualTo(refer('updated$i')),
              refer('isTrue'),
            ),
            _expect(
              refer('cleared$i'),
              refer('isNot').call(<Expression>[
                refer('equals').call(<Expression>[refer('updated$i')]),
              ]),
            ),
          ]);
        }
      }
      groups.add(
        _test('isolates every field in ==, hashCode and copyWith', rows),
      );
    }

    if (variant.fields.isNotEmpty) {
      final rows = <Code>[
        declareFinal('baseline')
            .assign(_samples.buildFromTrusted(variant, useMutated: false))
            .statement,
        declareFinal('validWire')
            .assign(
              refer('baseline').property('toWire').call(const <Expression>[]),
            )
            .statement,
      ];
      for (var i = 0; i < variant.fields.length; i++) {
        final field = variant.fields[i];
        rows.addAll(
          _boundaryErrRows(
            targetClass: cls,
            resultVar: 'bad$i',
            wireVar: 'validWire',
            setKey: field.wireKey,
            setValue: refer('Object').newInstance(const <Expression>[]),
            expectedPath: field.pointerPath,
          ),
        );
        if (field.isNullable) {
          rows.addAll(
            _nullableAbsenceRows(
              targetClass: cls,
              resultVar: 'omittedNullable_$i',
              wireVar: 'validWire',
              fieldName: field.name,
              wireKey: field.wireKey,
              removeKey: field.wireKey,
            ),
          );
          rows.addAll(
            _nullableAbsenceRows(
              targetClass: cls,
              resultVar: 'nullNullable_$i',
              wireVar: 'validWire',
              fieldName: field.name,
              wireKey: field.wireKey,
              setNull: true,
            ),
          );
        }
      }
      groups.add(
        _test('names the offending pointer on a bad wire field', rows),
      );
    }

    final mapEntryRows = _mapEntryRows(cls, variant);
    if (mapEntryRows.isNotEmpty) {
      groups.add(
        _test(
          'names the offending entry path inside a map-typed field',
          mapEntryRows,
        ),
      );
    }

    // `<Name>Fields` exists only for the archetypes that emit it: a concrete,
    // non-generic `@ZorphyEntity` / `@ZorphyValue` leaf with payload fields.
    if (variant.fields.isNotEmpty &&
        (spec.kind == ZorphyArchetypeKind.entity ||
            spec.kind == ZorphyArchetypeKind.value)) {
      groups.add(
        _test(
          'describes every field with its own wire key and pointer',
          _descriptorRows(cls, variant),
        ),
      );
    }

    if (variant.fields.isNotEmpty &&
        (spec.kind == ZorphyArchetypeKind.entity ||
            spec.kind == ZorphyArchetypeKind.value ||
            spec.kind == ZorphyArchetypeKind.union ||
            spec.kind == ZorphyArchetypeKind.state)) {
      groups.add(
        _test(
          'seeds deterministic, list-agreeing mock fixtures',
          _mockRows(cls, variant),
        ),
      );
    }

    if (spec.kind == ZorphyArchetypeKind.intent) {
      groups.add(
        _test(
          'asserts the replaySafe decision and the canonical intentDigest',
          _intentRows(spec, variant),
        ),
      );
    }

    return _group('$cls generated contract', groups);
  }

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
        .where((f) =>
            !f.isIgnored &&
            f.includeInDigest &&
            (spec.digestFieldNames.isEmpty ||
                spec.digestFieldNames.contains(f.name)))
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
          refer('ZorphyIntentDigest').property('compute').call(
            <Expression>[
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
            ],
          ),
        ]),
      ),
    ];
  }
}
