import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

/// The emitter is the piece the consumers inherit, so its output shape is
/// pinned here rather than discovered per consumer: named-argument
/// `fromTrusted`, `BoundaryErr` boundary rows, typed `resolvePath` rows, and
/// unconditional nullable clearing.
void main() {
  const sequence = ZorphyContractFieldSpec(
    name: 'sequence',
    dartTypeSource: 'int',
    typeKind: ContractFieldTypeKind.int,
  );
  const intentName = ZorphyContractFieldSpec(
    name: 'intentName',
    dartTypeSource: 'String',
    typeKind: ContractFieldTypeKind.string,
  );
  const replaySafe = ZorphyContractFieldSpec(
    name: 'replaySafe',
    dartTypeSource: 'bool',
    typeKind: ContractFieldTypeKind.bool,
  );
  const traceId = ZorphyContractFieldSpec(
    name: 'traceId',
    dartTypeSource: 'String?',
    typeKind: ContractFieldTypeKind.string,
    isNullable: true,
  );
  const buckets = ZorphyContractFieldSpec(
    name: 'buckets',
    dartTypeSource: 'Map<String, int>',
    typeKind: ContractFieldTypeKind.map,
    keyType: ZorphyContractFieldSpec(
      name: 'bucketsKey',
      dartTypeSource: 'String',
      typeKind: ContractFieldTypeKind.string,
    ),
    elementType: ZorphyContractFieldSpec(
      name: 'bucketsValue',
      dartTypeSource: 'int',
      typeKind: ContractFieldTypeKind.int,
    ),
  );
  const openMap = ZorphyContractFieldSpec(
    name: 'openMap',
    dartTypeSource: 'Map<String, Object?>',
    typeKind: ContractFieldTypeKind.map,
    keyType: ZorphyContractFieldSpec(
      name: 'openMapKey',
      dartTypeSource: 'String',
      typeKind: ContractFieldTypeKind.string,
    ),
    elementType: ZorphyContractFieldSpec(
      name: 'openMapValue',
      dartTypeSource: 'Object?',
      typeKind: ContractFieldTypeKind.object,
    ),
  );
  const variant = ZorphyContractVariantSpec(
    concreteClassName: 'ZfaWalRecord',
    fields: <ZorphyContractFieldSpec>[
      sequence,
      intentName,
      replaySafe,
      traceId,
      // A map-typed field on the base variant is what puts the entry path rows
      // in front of `emits formattable Dart`: without it that gate formats an
      // emission with no `_mapEntryRows` group at all, so nothing in the repo
      // parses the group before it lands in every consumer's generated file.
      buckets,
    ],
    pointerPaths: <String>[
      '/sequence',
      '/intentName',
      '/replaySafe',
      '/traceId',
      '/buckets',
    ],
  );
  const spec = ZorphyContractSpec(
    sourceLibraryUri: 'package:sample/durable/zfa_wal_record.dart',
    archetypeName: 'ZfaWalRecord',
    kind: ZorphyArchetypeKind.value,
    variants: <ZorphyContractVariantSpec>[variant],
  );

  group('ContractTestAstEmitter', () {
    final emitted = ContractTestAstEmitter().emit(spec);

    test('emits formattable Dart', () {
      final formatted = DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      ).format(emitted);
      expect(formatted, emitted, reason: 'emit must be format-stable');
    });

    test('constructs through the named-parameter fromTrusted', () {
      // `fromTrusted` takes named parameters; a positional wire-map call does
      // not compile against the generated constructor.
      expect(emitted, contains('ZfaWalRecord.fromTrusted('));
      expect(emitted, contains('sequence: '));
      expect(emitted, contains('intentName: '));
      expect(emitted, isNot(contains('fromTrusted(<String')));
    });

    test('asserts the boundary as a Result with the offending pointer', () {
      expect(emitted, contains('BoundaryErr<ZfaWalRecord>'));
      expect(emitted, contains('.isOk'));
      expect(emitted, contains(".path == '/sequence'"));
      expect(emitted, contains(".path == '/traceId'"));
      expect(emitted, contains('isA<BoundaryErr<ZfaWalRecord>>()'));
    });

    test('resolves every declared pointer and checks the reported path', () {
      for (final pointer in variant.pointerPaths) {
        expect(emitted, contains("resolvePath('$pointer')"));
      }
      expect(emitted, contains("lensSequence!.path"));
    });

    test('clears nullable fields unconditionally', () {
      expect(emitted, contains('copyWith(traceId: null)'));
      expect(emitted, contains('isNull'));
    });

    test('keeps the emitted file free of dynamic', () {
      expect(emitted, isNot(contains('dynamic')));
    });

    test('names every local lowerCamelCase for a strict consumer gate', () {
      expect(emitted, contains('lensSequence'));
      expect(emitted, isNot(contains('lens_')));
      expect(emitted, contains('updated0'));
      expect(emitted, isNot(contains('updated_')));
      expect(emitted, contains('cleared3'));
      expect(emitted, isNot(contains('cleared_')));
    });

    test('never emits a constructor form a lint rules out', () {
      // The un-instantiable shape is what reaches the empty-wire rows: a
      // non-nullable nested archetype this emitter cannot expand.
      const unexpandable = ZorphyContractSpec(
        archetypeName: r'$WrappedFailure',
        kind: ZorphyArchetypeKind.value,
        sourceLibraryUri: 'package:sample_pkg/failure.dart',
        variants: <ZorphyContractVariantSpec>[
          ZorphyContractVariantSpec(
            concreteClassName: 'WrappedFailure',
            fields: <ZorphyContractFieldSpec>[
              ZorphyContractFieldSpec(
                name: 'cause',
                dartTypeSource: 'AppFailure',
                typeKind: ContractFieldTypeKind.nestedZorphy,
              ),
            ],
            pointerPaths: <String>['/cause'],
          ),
        ],
      );
      final degraded = ContractTestAstEmitter().emit(unexpandable);

      expect(degraded, contains('final emptyWire = <String, Object?>{};'));
      expect(emitted, isNot(contains('Map<String, Object?>()')));
      expect(degraded, isNot(contains('Map<String, Object?>()')));
    });

    test(
      'asserts the type of the fromTrusted result instead of leaving it unused',
      () {
        expect(emitted, contains('expect(trusted, isA<ZfaWalRecord>());'));
      },
    );

    test('the generic-archetype placeholder imports only what it uses', () {
      final placeholder = ContractTestAstEmitter().emitUnsupported(
        'package:sample_pkg/src/async/async_slice.dart',
        const <String>['AsyncSlice'],
      );
      expect(placeholder, isNot(contains('package:sample_pkg')));
      expect(placeholder, contains('package:test/test.dart'));
    });

    test('emits field-descriptor rows for the archetypes that own them', () {
      final valueSpec = ContractTestAstEmitter().emit(spec);
      expect(
        valueSpec,
        contains(
          "expect(ZfaWalRecordFields.sequence.name, equals('sequence'));",
        ),
      );
      expect(valueSpec, contains('ZfaWalRecordFields.sequence.jsonKey'));
      expect(
        valueSpec,
        contains(
          "expect(ZfaWalRecordFields.sequence.pointer, equals('/sequence'));",
        ),
      );
      expect(
        valueSpec,
        contains('ZfaWalRecordFields.all.map((f) => f.name).toSet()'),
      );
      expect(valueSpec, contains('ZfaWalRecordFields.all.length'));
      expect(
        valueSpec,
        contains('describes every field with its own wire key and pointer'),
      );
    });

    test('omits field-descriptor rows for an archetype without that class', () {
      // A union leaf is not an entity/value node, so no `<Name>Fields` class is
      // emitted for it — the rows would not compile.
      const unionSpec = ZorphyContractSpec(
        archetypeName: r'$CachePolicy',
        kind: ZorphyArchetypeKind.union,
        sourceLibraryUri: 'package:sample_pkg/cache.dart',
        variants: <ZorphyContractVariantSpec>[
          ZorphyContractVariantSpec(
            concreteClassName: 'NoCachePolicy',
            fields: <ZorphyContractFieldSpec>[
              ZorphyContractFieldSpec(
                name: 'ttl',
                dartTypeSource: 'int',
                typeKind: ContractFieldTypeKind.int,
              ),
            ],
            pointerPaths: <String>['/ttl'],
          ),
        ],
      );
      final emittedUnion = ContractTestAstEmitter().emit(unionSpec);
      expect(emittedUnion, isNot(contains('NoCachePolicyFields')));
      expect(emittedUnion, contains('NoCachePolicyMockData'));
    });

    test('emits mock-seed determinism and list-agreement rows', () {
      expect(emitted, contains('ZfaWalRecordMockData.single(seed: 3)'));
      expect(emitted, contains('ZfaWalRecordMockData.list(count: 4)'));
      expect(emitted, contains('seededList.length'));
      expect(
        emitted,
        contains('seeds deterministic, list-agreeing mock fixtures'),
      );
    });

    test('is deterministic', () {
      expect(ContractTestAstEmitter().emit(spec), emitted);
    });

    test('pins the offending entry path inside a map-typed field', () {
      // The flat boundary row writes a bad value AT the field, so it can only
      // ever pin `/buckets`. A bad value INSIDE the map is the case the
      // `path + '/' + pointerToken(entry.key)` construction exists for, and
      // nothing pinned it.
      final withMap = ContractTestAstEmitter().emit(
        const ZorphyContractSpec(
          sourceLibraryUri: 'package:sample/durable/zfa_wal_record.dart',
          archetypeName: 'ZfaWalRecord',
          kind: ZorphyArchetypeKind.value,
          variants: <ZorphyContractVariantSpec>[
            ZorphyContractVariantSpec(
              concreteClassName: 'ZfaWalRecord',
              fields: <ZorphyContractFieldSpec>[sequence, buckets],
              pointerPaths: <String>['/sequence', '/buckets'],
            ),
          ],
        ),
      );

      expect(
        withMap,
        contains('names the offending entry path inside a map-typed field'),
      );
      expect(withMap, contains(".path == '/buckets/entry'"));
      expect(withMap, contains("<String, Object?>{'entry': Object()}"));
      // The nested row is an addition: the flat row keeps its own pointer.
      expect(withMap, contains(".path == '/buckets'"));
    });

    test('omits the entry row for a map every value survives', () {
      // `Map<String, Object?>` decodes each entry through
      // `_boundaryAs<Object?>`, which accepts every value (null included), so a
      // nested-entry row could never fail — it would be a false contract.
      final withOpenMap = ContractTestAstEmitter().emit(
        const ZorphyContractSpec(
          sourceLibraryUri: 'package:sample/durable/zfa_wal_record.dart',
          archetypeName: 'ZfaWalRecord',
          kind: ZorphyArchetypeKind.value,
          variants: <ZorphyContractVariantSpec>[
            ZorphyContractVariantSpec(
              concreteClassName: 'ZfaWalRecord',
              fields: <ZorphyContractFieldSpec>[sequence, openMap],
              pointerPaths: <String>['/sequence', '/openMap'],
            ),
          ],
        ),
      );

      expect(
        withOpenMap,
        isNot(
          contains('names the offending entry path inside a map-typed field'),
        ),
      );
      expect(withOpenMap, isNot(contains('/openMap/entry')));
    });

    test('emits an entry row only for map-typed, String-keyed fields', () {
      // Two of the guard's decision points are observable only from here: a
      // `List<int>` field carries an `elementType` like a map does, and a map
      // keyed by `Object` carries a `keyType` that is not `String`. Neither
      // can report its violations at `/field/entry` — the list decode reports
      // `/items`, and no `Object` key reaches `pointerToken` as a token — so a
      // row over either is a false contract in every consumer that declares
      // one. Two rejectable maps also pin the `badEntry$i` naming across more
      // than one field.
      const stamps = ZorphyContractFieldSpec(
        name: 'stamps',
        dartTypeSource: 'Map<String, DateTime>',
        typeKind: ContractFieldTypeKind.map,
        keyType: ZorphyContractFieldSpec(
          name: 'stampsKey',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
        elementType: ZorphyContractFieldSpec(
          name: 'stampsValue',
          dartTypeSource: 'DateTime',
          typeKind: ContractFieldTypeKind.dateTime,
        ),
      );
      const items = ZorphyContractFieldSpec(
        name: 'items',
        dartTypeSource: 'List<int>',
        typeKind: ContractFieldTypeKind.list,
        elementType: ZorphyContractFieldSpec(
          name: 'itemsValue',
          dartTypeSource: 'int',
          typeKind: ContractFieldTypeKind.int,
        ),
      );
      final emitted = ContractTestAstEmitter().emit(
        const ZorphyContractSpec(
          sourceLibraryUri: 'package:sample/durable/zfa_wal_record.dart',
          archetypeName: 'ZfaWalRecord',
          kind: ZorphyArchetypeKind.value,
          variants: <ZorphyContractVariantSpec>[
            ZorphyContractVariantSpec(
              concreteClassName: 'ZfaWalRecord',
              fields: <ZorphyContractFieldSpec>[items, buckets, stamps],
              pointerPaths: <String>['/items', '/buckets', '/stamps'],
            ),
          ],
        ),
      );

      expect(emitted, isNot(contains('/items/entry')));
      expect(emitted, contains(".path == '/buckets/entry'"));
      expect(emitted, contains(".path == '/stamps/entry'"));
      // The row variable is indexed by the rejectable field, not by the field
      // position — `items` must not consume an index.
      expect(emitted, contains('badEntry0'));
      expect(emitted, contains('badEntry1'));
      expect(emitted, isNot(contains('badEntry2')));
    });

    test('omits the entry row for a map whose key is not a String', () {
      const flagged = ZorphyContractFieldSpec(
        name: 'flagged',
        dartTypeSource: 'Map<Object, int>',
        typeKind: ContractFieldTypeKind.map,
        keyType: ZorphyContractFieldSpec(
          name: 'flaggedKey',
          dartTypeSource: 'Object',
          typeKind: ContractFieldTypeKind.object,
        ),
        elementType: ZorphyContractFieldSpec(
          name: 'flaggedValue',
          dartTypeSource: 'int',
          typeKind: ContractFieldTypeKind.int,
        ),
      );
      final withObjectKey = ContractTestAstEmitter().emit(
        const ZorphyContractSpec(
          sourceLibraryUri: 'package:sample/durable/zfa_wal_record.dart',
          archetypeName: 'ZfaWalRecord',
          kind: ZorphyArchetypeKind.value,
          variants: <ZorphyContractVariantSpec>[
            ZorphyContractVariantSpec(
              concreteClassName: 'ZfaWalRecord',
              fields: <ZorphyContractFieldSpec>[flagged, buckets],
              pointerPaths: <String>['/flagged', '/buckets'],
            ),
          ],
        ),
      );

      expect(withObjectKey, isNot(contains('/flagged/entry')));
      expect(withObjectKey, contains(".path == '/buckets/entry'"));
    });
  });

  group('ContractTestAstEmitter pinned surface', () {
    String render(Spec spec) => spec
        .accept(
          DartEmitter.scoped(orderDirectives: true, useNullSafetySyntax: true),
        )
        .toString();

    const unionSpec = ZorphyContractSpec(
      archetypeName: r'$CachePolicy',
      kind: ZorphyArchetypeKind.union,
      sourceLibraryUri: 'package:sample_pkg/cache.dart',
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'NoCachePolicy',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'ttl',
              dartTypeSource: 'int',
              typeKind: ContractFieldTypeKind.int,
            ),
          ],
          pointerPaths: <String>['/ttl'],
        ),
        ZorphyContractVariantSpec(
          concreteClassName: 'TtlCachePolicy',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'seconds',
              dartTypeSource: 'int',
              typeKind: ContractFieldTypeKind.int,
            ),
          ],
          pointerPaths: <String>['/seconds'],
        ),
      ],
    );

    const unbuildableUnion = ZorphyContractSpec(
      archetypeName: r'$CachePolicy',
      kind: ZorphyArchetypeKind.union,
      sourceLibraryUri: 'package:sample_pkg/cache.dart',
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'NoCachePolicy',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'cause',
              dartTypeSource: 'AppFailure',
              typeKind: ContractFieldTypeKind.nestedZorphy,
            ),
          ],
          pointerPaths: <String>['/cause'],
        ),
        ZorphyContractVariantSpec(
          concreteClassName: 'TtlCachePolicy',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'cause',
              dartTypeSource: 'AppFailure',
              typeKind: ContractFieldTypeKind.nestedZorphy,
            ),
          ],
          pointerPaths: <String>['/cause'],
        ),
      ],
    );

    const twoVariantUnion = ZorphyContractSpec(
      archetypeName: r'$Shape',
      kind: ZorphyArchetypeKind.union,
      sourceLibraryUri: 'package:sample_pkg/shape.dart',
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'Circle',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'radius',
              dartTypeSource: 'double',
              typeKind: ContractFieldTypeKind.double,
            ),
          ],
          pointerPaths: <String>['/radius'],
        ),
        ZorphyContractVariantSpec(
          concreteClassName: 'Square',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'side',
              dartTypeSource: 'double',
              typeKind: ContractFieldTypeKind.double,
            ),
          ],
          pointerPaths: <String>['/side'],
        ),
      ],
    );

    const lensSpec = ZorphyContractSpec(
      archetypeName: 'Pointer',
      kind: ZorphyArchetypeKind.value,
      sourceLibraryUri: 'package:sample_pkg/pointer.dart',
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'Pointer',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'v2Count',
              dartTypeSource: 'int',
              typeKind: ContractFieldTypeKind.int,
            ),
            ZorphyContractFieldSpec(
              name: 'traceId',
              dartTypeSource: 'String',
              typeKind: ContractFieldTypeKind.string,
            ),
          ],
          pointerPaths: <String>['/v2Count', '/traceId'],
        ),
      ],
    );

    const nonNullableVariant = ZorphyContractSpec(
      archetypeName: 'Plain',
      kind: ZorphyArchetypeKind.value,
      sourceLibraryUri: 'package:sample_pkg/plain.dart',
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'Plain',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'count',
              dartTypeSource: 'int',
              typeKind: ContractFieldTypeKind.int,
            ),
          ],
          pointerPaths: <String>['/count'],
        ),
      ],
    );

    const noClearVariant = ZorphyContractSpec(
      archetypeName: 'Opaque',
      kind: ZorphyArchetypeKind.value,
      sourceLibraryUri: 'package:sample_pkg/opaque.dart',
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'Opaque',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'note',
              dartTypeSource: 'String?',
              typeKind: ContractFieldTypeKind.string,
              isNullable: true,
            ),
          ],
          pointerPaths: <String>['/note'],
          supportsNullableClear: false,
        ),
      ],
    );

    test('the emitted suite imports the annotation and test packages', () {
      final emitted = ContractTestAstEmitter().emit(spec);
      expect(emitted, contains("import 'package:test/test.dart';"));
      expect(
        emitted,
        contains("import 'package:zorphy_annotation/zorphy_annotation.dart';"),
      );

      final library = render(ContractTestAstEmitter().buildLibrary(spec));
      expect(library, contains("import 'package:test/test.dart';"));
      expect(
        library,
        contains("import 'package:zorphy_annotation/zorphy_annotation.dart';"),
      );
    });

    test('the unsupported placeholder carries its explanatory comments', () {
      final placeholder = ContractTestAstEmitter().emitUnsupported(
        'package:sample_pkg/src/async/async_slice.dart',
        const <String>['AsyncSlice'],
      );
      expect(
        placeholder,
        contains('GENERATED CONTRACT TEST - DO NOT MODIFY BY HAND.'),
      );
      expect(
        placeholder,
        contains('No suite is emitted for a generic archetype'),
      );
    });

    test('buildLibrary emits the union group only for a union kind', () {
      final union = render(ContractTestAstEmitter().buildLibrary(unionSpec));
      final value = render(ContractTestAstEmitter().buildLibrary(spec));
      expect(union, contains('union contract'));
      expect(value, isNot(contains('union contract')));
    });

    test('discriminator rows pin the discriminator pointer', () {
      // The spec's default discriminator is `$type`, emitted as an escaped
      // literal; each branch of the union group pins its pointer.
      final path = RegExp(RegExp.escape(r"v.path == '/\$type'"));
      final buildable = ContractTestAstEmitter().emit(unionSpec);
      expect(path.allMatches(buildable).length, 2);

      final unbuildable = ContractTestAstEmitter().emit(unbuildableUnion);
      expect(path.allMatches(unbuildable).length, 1);
    });

    test('a union variant salt separates every buildable variant', () {
      final emitted = ContractTestAstEmitter().emit(twoVariantUnion);
      expect(emitted, contains('variant1 = Square.fromTrusted(side: 11.5)'));
    });

    String mockEmitted(
      ContractFieldTypeKind kind, {
      required String name,
      List<String> enumValues = const <String>[],
    }) => ContractTestAstEmitter().emit(
      ZorphyContractSpec(
        archetypeName: 'Widget',
        kind: ZorphyArchetypeKind.value,
        sourceLibraryUri: 'package:sample_pkg/widget.dart',
        variants: <ZorphyContractVariantSpec>[
          ZorphyContractVariantSpec(
            concreteClassName: 'Widget',
            fields: <ZorphyContractFieldSpec>[
              ZorphyContractFieldSpec(
                name: name,
                dartTypeSource: 'T',
                typeKind: kind,
                enumValues: enumValues,
              ),
            ],
            pointerPaths: <String>['/$name'],
          ),
        ],
      ),
    );

    test('mock rows vary by seed for each seed-varying kind alone', () {
      // One kind per variant: a later kind in the same variant would keep the
      // any() true even when an earlier disjunct is mutated to &&.
      for (final kind in const <ContractFieldTypeKind>[
        ContractFieldTypeKind.string,
        ContractFieldTypeKind.int,
        ContractFieldTypeKind.double,
        ContractFieldTypeKind.num,
      ]) {
        expect(
          mockEmitted(kind, name: 'f'),
          contains('single(seed: 9)'),
          reason: '$kind',
        );
      }
      expect(
        mockEmitted(
          ContractFieldTypeKind.enumType,
          name: 'e',
          enumValues: const <String>['a', 'b'],
        ),
        contains('single(seed: 9)'),
      );
    });

    test('mock rows do not vary by seed for a bool or a single-case enum', () {
      expect(
        mockEmitted(ContractFieldTypeKind.bool, name: 'flag'),
        isNot(contains('single(seed: 9)')),
      );
      expect(
        mockEmitted(
          ContractFieldTypeKind.enumType,
          name: 'mode',
          enumValues: const <String>['only'],
        ),
        isNot(contains('single(seed: 9)')),
      );
    });

    test('lens locals are lowerCamelCase for digits and capitals', () {
      final emitted = ContractTestAstEmitter().emit(lensSpec);
      expect(emitted, contains('lensV2Count'));
      expect(emitted, contains('lensTraceId'));
    });

    test('a clear row needs a nullable field on a clearing variant', () {
      expect(
        ContractTestAstEmitter().emit(nonNullableVariant),
        isNot(contains('cleared0')),
      );
      expect(
        ContractTestAstEmitter().emit(noClearVariant),
        isNot(contains('cleared0')),
      );
    });

    test('both nullable-absence shapes are emitted', () {
      final emitted = ContractTestAstEmitter().emit(spec);
      expect(emitted, contains('omittedNullable_3'));
      expect(emitted, contains('nullNullable_3'));
    });

    test('the isolates group declares its own baseline first', () {
      final emitted = ContractTestAstEmitter().emit(spec);
      expect(RegExp('final baseline =').allMatches(emitted).length, 4);
      expect(
        emitted,
        contains('isolates every field in ==, hashCode and copyWith'),
      );
    });

    test('wire copies keep the String, Object? map type', () {
      final emitted = ContractTestAstEmitter().emit(spec);
      expect(emitted, contains('Map<String, Object?>.of(validWire)'));
    });
  });

  group('mock seed-variance row', () {
    String emitFor(
      ContractFieldTypeKind kind, {
      List<String> enumValues = const <String>[],
      String dartTypeSource = 'String',
    }) {
      final spec = ZorphyContractSpec(
        sourceLibraryUri: 'package:sample/durable/sample_record.dart',
        archetypeName: 'SampleRecord',
        kind: ZorphyArchetypeKind.value,
        variants: <ZorphyContractVariantSpec>[
          ZorphyContractVariantSpec(
            concreteClassName: 'SampleRecord',
            fields: <ZorphyContractFieldSpec>[
              ZorphyContractFieldSpec(
                name: 'value',
                dartTypeSource: dartTypeSource,
                typeKind: kind,
                enumValues: enumValues,
              ),
            ],
            pointerPaths: const <String>['/value'],
          ),
        ],
      );
      return ContractTestAstEmitter().emit(spec);
    }

    final seedVariance = RegExp(
      r'isNot\(equals\(SampleRecordMockData\.single\(seed: 9\)\)\)',
    );

    test('every scalar kind alone makes the seed vary', () {
      for (final kind in <ContractFieldTypeKind>[
        ContractFieldTypeKind.string,
        ContractFieldTypeKind.int,
        ContractFieldTypeKind.double,
        ContractFieldTypeKind.num,
      ]) {
        expect(emitFor(kind), contains(seedVariance), reason: '$kind');
      }
    });

    test('a kind that cannot vary by seed omits the row', () {
      expect(
        emitFor(ContractFieldTypeKind.bool),
        isNot(contains(seedVariance)),
      );
    });

    test('an enum varies only when it has more than one value', () {
      expect(
        emitFor(
          ContractFieldTypeKind.enumType,
          enumValues: const <String>['only'],
          dartTypeSource: 'Only',
        ),
        isNot(contains(seedVariance)),
      );
      expect(
        emitFor(
          ContractFieldTypeKind.enumType,
          enumValues: const <String>['left', 'right'],
          dartTypeSource: 'Side',
        ),
        contains(seedVariance),
      );
    });

    group('issue 1454: intent digest/replaySafe and state rows', () {
      ZorphyContractSpec buildIntentSpec() => ZorphyContractSpec(
            sourceLibraryUri: 'package:sample_pkg/lib/src/intent.dart',
            archetypeName: 'ZfaRefreshIntent',
            kind: ZorphyArchetypeKind.intent,
            discriminatorKey: 'kind',
            replaySafe: false,
            intentName: 'RefreshSession',
            digestFieldNames: const <String>['target', 'attempt'],
            variants: [
              ZorphyContractVariantSpec(
                concreteClassName: 'ZfaRefreshIntent',
                fields: [
                  ZorphyContractFieldSpec(
                    name: 'target',
                    dartTypeSource: 'String',
                    typeKind: ContractFieldTypeKind.string,
                  ),
                  ZorphyContractFieldSpec(
                    name: 'attempt',
                    dartTypeSource: 'int',
                    typeKind: ContractFieldTypeKind.int,
                  ),
                ],
                pointerPaths: const <String>['/target', '/attempt'],
              ),
            ],
          );

      test('an intent emits replaySafe and intentDigest rows', () {
        final generated = ContractTestAstEmitter().emit(buildIntentSpec());
        expect(generated, contains('replaySafe'));
        expect(generated, contains('ZorphyIntentDigest.compute'));
        expect(generated, contains('RefreshSession'));
      });

      test('a state emits class-level rows without the entity-only Fields registry', () {
        final spec = ZorphyContractSpec(
          sourceLibraryUri: 'package:sample_pkg/lib/src/state.dart',
          archetypeName: 'ZfaStateNode',
          kind: ZorphyArchetypeKind.state,
          discriminatorKey: 'kind',
          variants: [
            ZorphyContractVariantSpec(
              concreteClassName: 'ZfaStateNode',
              fields: [
                ZorphyContractFieldSpec(
                  name: 'id',
                  dartTypeSource: 'String',
                  typeKind: ContractFieldTypeKind.string,
                ),
                ZorphyContractFieldSpec(
                  name: 'revision',
                  dartTypeSource: 'int',
                  typeKind: ContractFieldTypeKind.int,
                ),
              ],
              pointerPaths: const <String>['/id', '/revision'],
            ),
          ],
        );
        final generated = ContractTestAstEmitter().emit(spec);
        expect(generated, contains('ZfaStateNode.fromTrusted('));
        expect(generated, contains('resolvePath'));
        expect(generated, isNot(contains('ZfaStateNodeFields')));
      });
    });
  });
}
