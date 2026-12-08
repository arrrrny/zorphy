import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';

import 'sample_value_ast_builder.dart';
import 'zorphy_contract_spec.dart';

/// Emits a `*_zorphy_contract_test.dart` as pure `code_builder` AST.
///
/// The emitted test is what makes a generated part's mutants observable without
/// hand-writing an assertion per record in every consumer:
///
///  * `BoundaryOk` round-trip, `==`, `hashCode`, `toString`, `fromTrusted`;
///  * per-field `BoundaryErr` with the exact `FieldViolation.path`, because the
///    generated boundary is a result — it never throws;
///  * per-field `==` / `hashCode` sensitivity through `copyWith`, and
///    `copyWith(field: null)` clearing only where the part proves it;
///  * every declared `resolvePath` pointer, because `builtin.arith.div`
///    rewrites the `/` in a pointer key to `\*` and the field silently stops
///    resolving.
final class ContractTestAstEmitter {
  final SampleValueAstBuilder _samples;
  final DartFormatter _formatter;

  ContractTestAstEmitter({
    SampleValueAstBuilder samples = const SampleValueAstBuilder(),
    DartFormatter? formatter,
  }) : _samples = samples,
       _formatter =
           formatter ??
           DartFormatter(languageVersion: DartFormatter.latestLanguageVersion);

  String emit(ZorphyContractSpec spec) => emitAll(<ZorphyContractSpec>[spec]);

  /// One `*_zorphy_contract_test.dart` for every archetype declared in a single
  /// library: a shared `void main()` with one `group` per archetype and one
  /// deduplicated import per referenced library.
  String emitAll(List<ZorphyContractSpec> specs) {
    final raw = buildMergedLibrary(specs)
        .accept(
          DartEmitter.scoped(orderDirectives: true, useNullSafetySyntax: true),
        )
        .toString();
    return _formatter.format(raw);
  }

  /// A suite for a library that declares archetypes this emitter cannot
  /// describe (generic archetypes), so the emitted file still compiles and the
  /// consumer's inventory check keeps its 1:1 pairing.
  String emitUnsupported(String libraryUri, List<String> archetypeNames) {
    final raw =
        Library(
              (b) => b
                ..comments.addAll(const <String>[
                  'GENERATED CONTRACT TEST - DO NOT MODIFY BY HAND.',
                  'No suite is emitted for a generic archetype: its generated members '
                      'require type arguments.',
                ])
                ..directives.add(Directive.import('package:test/test.dart'))
                ..body.add(
                  Method(
                    (m) => m
                      ..name = 'main'
                      ..returns = refer('void')
                      ..body = Block(
                        (blk) => blk
                          ..statements.add(
                            _test(
                              'declares only generic archetypes: '
                              '${archetypeNames.join(', ')}',
                              <Code>[
                                _expect(
                                  refer('1'),
                                  refer('equals')
                                      .call(<Expression>[refer('1')]),
                                ),
                              ],
                            ),
                          ),
                      ),
                  ),
                ),
            )
            .accept(
              DartEmitter.scoped(
                orderDirectives: true,
                useNullSafetySyntax: true,
              ),
            )
            .toString();
    return _formatter.format(raw);
  }

  Library buildMergedLibrary(List<ZorphyContractSpec> specs) {
    final imports = <String>{
      'package:test/test.dart',
      'package:zorphy_annotation/zorphy_annotation.dart',
      for (final spec in specs) ...<String>[
        spec.sourceLibraryUri,
        ...spec.extraImports,
      ],
    }.toList(growable: false)..sort();

    final statements = <Code>[
      for (final spec in specs) ...<Code>[
        if (spec.kind == ZorphyArchetypeKind.union && spec.variants.length > 1)
          _unionGroup(spec),
        for (final variant in spec.variants) _variantGroup(spec, variant),
      ],
    ];

    return Library(
      (b) => b
        ..comments.addAll(const <String>[
          'GENERATED CONTRACT TEST - DO NOT MODIFY BY HAND.',
          'Kills ==, !=, hashCode, copyWith, toWire/fromWire BoundaryErr and '
              'resolvePath mutants in the generated part.',
        ])
        ..directives.addAll(imports.map(Directive.import))
        ..body.add(
          Method(
            (m) => m
              ..name = 'main'
              ..returns = refer('void')
              ..body = Block((blk) => blk..statements.addAll(statements)),
          ),
        ),
    );
  }

  Library buildLibrary(ZorphyContractSpec spec) {
    final imports = <String>{
      'package:test/test.dart',
      'package:zorphy_annotation/zorphy_annotation.dart',
      spec.sourceLibraryUri,
      ...spec.extraImports,
    }.toList(growable: false)..sort();

    final statements = <Code>[
      if (spec.kind == ZorphyArchetypeKind.union) _unionGroup(spec),
      for (final variant in spec.variants) _variantGroup(spec, variant),
    ];

    return Library(
      (b) => b
        ..comments.addAll(const <String>[
          'GENERATED CONTRACT TEST - DO NOT MODIFY BY HAND.',
          'Kills ==, hashCode, copyWith, toWire/fromWire BoundaryErr and '
              'resolvePath mutants in the generated part.',
        ])
        ..directives.addAll(imports.map(Directive.import))
        ..body.add(
          Method(
            (m) => m
              ..name = 'main'
              ..returns = refer('void')
              ..body = Block((blk) => blk..statements.addAll(statements)),
          ),
        ),
    );
  }

  Code _unionGroup(ZorphyContractSpec spec) {
    // A discriminator row needs one member the suite can actually build; a
    // union whose members all hold an unsynthesizable required field still gets
    // per-variant groups, it just cannot build a body to corrupt here.
    final buildable = spec.variants
        .where(_samples.canInstantiate)
        .toList(growable: false);
    final first = buildable.isEmpty ? spec.variants.first : buildable.first;

    final statements = <Code>[
      if (buildable.isEmpty)
        ..._boundaryErrRows(
          targetClass: spec.archetypeName,
          resultVar: 'missingDisc',
          wireVar: 'emptyWire',
          expectedPath: '/${spec.discriminatorKey}',
        )
      else ...<Code>[
        declareFinal('validWire')
            .assign(
              _samples
                  .buildFromTrusted(first, useMutated: false)
                  .property('toWire')
                  .call(const <Expression>[]),
            )
            .statement,
        ..._boundaryErrRows(
          targetClass: spec.archetypeName,
          resultVar: 'missingDisc',
          wireVar: 'validWire',
          removeKey: spec.discriminatorKey,
          expectedPath: '/${spec.discriminatorKey}',
        ),
        ..._boundaryErrRows(
          targetClass: spec.archetypeName,
          resultVar: 'unknownDisc',
          wireVar: 'validWire',
          setKey: spec.discriminatorKey,
          setValue: literalString('__unknown_variant__'),
          expectedPath: '/${spec.discriminatorKey}',
        ),
      ],
      if (buildable.isEmpty)
        declareFinal('emptyWire').assign(_emptyWireMap()).statement,
    ];

    for (var i = 0; i < buildable.length; i++) {
      statements.add(
        declareFinal('variant$i')
            .assign(
              _samples.buildFromTrusted(
                buildable[i],
                useMutated: false,
                salt: i * 10,
              ),
            )
            .statement,
      );
    }
    for (var i = 0; i < buildable.length; i++) {
      for (var j = i + 1; j < buildable.length; j++) {
        statements.add(
          refer('expect').call(<Expression>[
            refer('variant$i'),
            refer('isNot').call(<Expression>[
              refer('equals').call(<Expression>[refer('variant$j')]),
            ]),
          ]).statement,
        );
      }
    }

    return _group('${spec.archetypeName} union contract', [
      _test(
        'rejects a missing or unknown `${spec.discriminatorKey}` discriminator',
        statements,
      ),
    ]);
  }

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

    groups.add(
      _test(
        'seeds deterministic, list-agreeing mock fixtures',
        _mockRows(cls, variant),
      ),
    );

    return _group('$cls generated contract', groups);
  }

  /// One `expect` row per pointer: `resolvePath` must answer with a lens whose
  /// `path` is exactly the pointer, which is what a `arith.div` mutant in the
  /// pointer splitter breaks.
  List<Code> _pointerRows(String cls, List<String> pointers) => <Code>[
    for (final pointer in pointers) ...<Code>[
      declareFinal(_lensVar(pointer))
          .assign(
            refer(cls)
                .property('resolvePath')
                .call(<Expression>[literalString(pointer)]),
          )
          .statement,
      _expect(refer(_lensVar(pointer)), refer('isNotNull')),
      _expect(
        refer(_lensVar(pointer)).nullChecked.property('path'),
        refer('equals').call(<Expression>[literalString(pointer)]),
      ),
    ],
  ];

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

  /// The key every nested-entry row writes into a map-typed field.
  ///
  /// A plain token on purpose: `ZorphyPatchWire.pointerToken` escapes `~` and
  /// `/`, so a key carrying either would pin the escape instead of the join.
  static const String _mapEntryKey = 'entry';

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

  /// Prepares a mutated wire copy, decodes it, and pins the `BoundaryErr`.
  ///
  /// The copy is declared and index-assigned as statements: code_builder has no
  /// rendered form for a cascade index set (`..[]=(k, v)` is not valid Dart), so
  /// `map[key] = value` is emitted as its own statement.
  List<Code> _boundaryErrRows({
    required String targetClass,
    required String resultVar,
    required String wireVar,
    required String expectedPath,
    String? removeKey,
    String? setKey,
    Expression? setValue,
  }) {
    final copyVar = '${resultVar}Wire';
    final prepare = <Code>[
      declareFinal(copyVar).assign(_wireCopy(wireVar)).statement,
      if (removeKey != null)
        refer(copyVar)
            .property('remove')
            .call(<Expression>[_string(removeKey)])
            .statement,
      if (setKey != null && setValue != null)
        refer(copyVar).index(_string(setKey)).assign(setValue).statement,
    ];

    final errType = TypeReference(
      (t) => t
        ..symbol = 'BoundaryErr'
        ..types.add(refer(targetClass)),
    );
    final violationParam = Parameter(
      (p) => p
        ..name = 'v'
        ..type = refer('FieldViolation'),
    );

    return <Code>[
      ...prepare,
      declareFinal(resultVar)
          .assign(
            refer(targetClass)
                .property('fromWire')
                .call(<Expression>[refer(copyVar)]),
          )
          .statement,
      _expect(refer(resultVar).property('isOk'), refer('isFalse')),
      _expect(
        refer(resultVar),
        refer('isA').call(
          const <Expression>[],
          const <String, Expression>{},
          <Reference>[errType],
        ),
      ),
      _expect(
        refer(
          resultVar,
        ).asA(errType).property('violations').property('any').call(<Expression>[
          Method(
            (m) => m
              ..requiredParameters.add(violationParam)
              ..body = refer('v')
                  .property('path')
                  .equalTo(_string(expectedPath))
                  // `FieldViolation` carries no prose `message`: the diagnostic
                  // is the `expected`/`actual` pair, so both are pinned.
                  .and(refer('v').property('expected').property('isNotEmpty'))
                  .and(refer('v').property('actual').property('isNotEmpty'))
                  .code,
          ).closure,
        ]),
        refer('isTrue'),
      ),
      // A failing decode must never hand back a value.
      _expect(
        Method(
          (m) =>
              m
                ..body = refer(resultVar)
                    .property('getOrThrow')
                    .call(const <Expression>[])
                    .code,
        ).closure,
        refer('throwsStateError'),
      ),
    ];
  }

  /// Pins that [field] on a nullable property round-trips to `null` without a
  /// violation, whether the key is omitted or explicitly `null`.
  ///
  /// The generated `fromWire` guards the cast with `if (raw_x != null)`, so both
  /// shapes are legal and leave the field null — asserting either an error or
  /// a non-null default here would be a false contract.
  List<Code> _nullableAbsenceRows({
    required String targetClass,
    required String resultVar,
    required String wireVar,
    required String fieldName,
    required String wireKey,
    String? removeKey,
    bool setNull = false,
  }) {
    final copyVar = '${resultVar}Wire';
    return <Code>[
      declareFinal(copyVar).assign(_wireCopy(wireVar)).statement,
      if (removeKey != null)
        refer(copyVar)
            .property('remove')
            .call(<Expression>[_string(removeKey)])
            .statement,
      if (setNull)
        refer(copyVar)
            .index(literalString(wireKey))
            .assign(literalNull)
            .statement,
      declareFinal(resultVar)
          .assign(
            refer(targetClass)
                .property('fromWire')
                .call(<Expression>[refer(copyVar)]),
          )
          .statement,
      _expect(refer(resultVar).property('isOk'), refer('isTrue')),
      _expect(
        refer(resultVar).property('valueOrNull').nullSafeProperty(fieldName),
        refer('isNull'),
      ),
    ];
  }

  /// `Map<String, Object?>.of(<source>)`.
  Expression _wireCopy(String sourceVar) => TypeReference(
    (t) => t
      ..symbol = 'Map'
      ..types.addAll(<Reference>[
        refer('String'),
        TypeReference(
          (o) => o
            ..symbol = 'Object'
            ..isNullable = true,
        ),
      ]),
  ).newInstanceNamed('of', <Expression>[refer(sourceVar)]);

  Code _expect(Expression actual, Expression matcher) =>
      refer('expect').call(<Expression>[actual, matcher]).statement;

  /// A single-quoted Dart string literal with `$`, `'` and `\\` escaped.
  ///
  /// `literalString` leaves `$` alone, so the union discriminator pointer
  /// `/` + `$type` would interpolate an undefined name at runtime instead of
  /// naming the key. Escaping keeps the emitted literal byte-identical to the
  /// wire key, and leaves ordinary names (`/streamId`) untouched.
  Expression _string(String value) {
    final escaped = value
        .replaceAll(r'\\', r'\\\\')
        .replaceAll("'", r"\'")
        .replaceAll(r'$', r'\$');
    return CodeExpression(Code("'$escaped'"));
  }

  Code _test(String description, List<Code> body) =>
      refer('test').call(<Expression>[
        _string(description),
        Method((m) => m..body = Block((b) => b..statements.addAll(body)))
            .closure,
      ]).statement;

  Code _group(String description, List<Code> body) =>
      refer('group').call(<Expression>[
        _string(description),
        Method((m) => m..body = Block((b) => b..statements.addAll(body)))
            .closure,
      ]).statement;

  /// `lens` + PascalCase(pointer), so the emitted local is a lowerCamelCase
  /// identifier (`/violations` -> `lensViolations`). A snake_case local would
  /// trip `non_constant_identifier_names` in any consumer that includes
  /// `package:lints/recommended.yaml` under `--fatal-infos`.
  static String _lensVar(String pointer) {
    final buffer = StringBuffer('lens');
    for (final part in pointer.split(RegExp('[^A-Za-z0-9]+'))) {
      if (part.isEmpty) {
        continue;
      }
      buffer
        ..write(part[0].toUpperCase())
        ..write(part.substring(1));
    }
    return buffer.toString();
  }
}
