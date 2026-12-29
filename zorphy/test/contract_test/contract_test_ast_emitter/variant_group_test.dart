// Paired test for
// `lib/src/contract_test/contract_test_ast_emitter/variant_group.dart`.
//
// A variant group branches on what the sample builder can synthesize: a fully
// instantiable variant gets the round-trip/isolation/boundary surface, an
// unbuildable one keeps only the rows that need no sample, and per FIELD an
// unsynthesizable type is skipped in isolation while its boundary row stays.

import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

ZorphyContractSpec _value(
  List<ZorphyContractFieldSpec> fields, {
  bool hasFromTrusted = true,
  bool supportsNullableClear = true,
  ZorphyArchetypeKind kind = ZorphyArchetypeKind.value,
}) => ZorphyContractSpec(
  sourceLibraryUri: 'package:sample/record.dart',
  archetypeName: 'Record',
  kind: kind,
  variants: <ZorphyContractVariantSpec>[
    ZorphyContractVariantSpec(
      concreteClassName: 'Record',
      fields: fields,
      pointerPaths: <String>[for (final f in fields) f.pointerPath],
      hasFromTrusted: hasFromTrusted,
      supportsNullableClear: supportsNullableClear,
    ),
  ],
);

ZorphyContractSpec _intentSpec(
  List<ZorphyContractFieldSpec> fields, {
  List<String> digestFieldNames = const <String>[],
}) => ZorphyContractSpec(
  sourceLibraryUri: 'package:sample/lib/src/intent.dart',
  archetypeName: 'ZfaRefreshIntent',
  kind: ZorphyArchetypeKind.intent,
  discriminatorKey: 'kind',
  replaySafe: false,
  intentName: 'RefreshSession',
  digestFieldNames: digestFieldNames,
  variants: [
    ZorphyContractVariantSpec(
      concreteClassName: 'ZfaRefreshIntent',
      fields: fields,
      pointerPaths: <String>[for (final f in fields) f.pointerPath],
    ),
  ],
);

ZorphyContractSpec _stateSpec() => ZorphyContractSpec(
  sourceLibraryUri: 'package:sample/lib/src/state.dart',
  archetypeName: 'ZfaStateNode',
  kind: ZorphyArchetypeKind.state,
  discriminatorKey: 'kind',
  variants: [
    ZorphyContractVariantSpec(
      concreteClassName: 'ZfaStateNode',
      fields: <ZorphyContractFieldSpec>[
        const ZorphyContractFieldSpec(
          name: 'id',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
        const ZorphyContractFieldSpec(
          name: 'revision',
          dartTypeSource: 'int',
          typeKind: ContractFieldTypeKind.int,
        ),
      ],
      pointerPaths: const <String>['/id', '/revision'],
    ),
  ],
);

void main() {
  const plain = ZorphyContractFieldSpec(
    name: 'count',
    dartTypeSource: 'int',
    typeKind: ContractFieldTypeKind.int,
  );

  test('an unbuildable variant keeps pointers and one wire rejection', () {
    final emitted = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[
        const ZorphyContractFieldSpec(
          name: 'cause',
          dartTypeSource: 'AppFailure',
          typeKind: ContractFieldTypeKind.nestedZorphy,
        ),
      ]),
    );

    expect(emitted, contains('resolves every declared JSON pointer'));
    expect(emitted, contains("resolvePath('/cause')"));
    expect(emitted, contains('rejects a wire missing a required field'));
    expect(emitted, contains('final emptyResult'));
    expect(emitted, isNot(contains('final baseline =')));
  });

  test('an unsynthesizable field is skipped in isolation, not in boundary', () {
    // A NULLABLE unowned class keeps the variant instantiable but has no
    // sample: the isolation group must skip it (a bad literal would not
    // compile) while the boundary group still corrupts every field.
    final emitted = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[
        const ZorphyContractFieldSpec(
          name: 'cause',
          dartTypeSource: 'AppFailure?',
          typeKind: ContractFieldTypeKind.nestedZorphy,
          isNullable: true,
        ),
        plain,
      ]),
    );

    expect(
      emitted,
      contains('isolates every field in ==, hashCode and copyWith'),
    );
    expect(emitted, isNot(contains('final updated0')));
    expect(emitted, contains('final updated1'));
    expect(emitted, contains('final bad0 ='));
    expect(emitted, contains('final bad1 ='));
    expect(emitted, contains('omittedNullable_0Wire.remove(\'cause\')'));
  });

  test('fromTrusted rows follow the variant flag', () {
    final withTrusted = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[plain]),
    );
    final withoutTrusted = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[plain], hasFromTrusted: false),
    );

    expect(withTrusted, contains('final trusted ='));
    expect(withTrusted, contains('isA<Record>()'));
    expect(withoutTrusted, isNot(contains('final trusted =')));
    expect(withoutTrusted, isNot(contains('isA<Record>()')));
  });

  test(
    'a fieldless variant emits no mock-fixtures group and isolates nothing',
    () {
      final emitted = ContractTestAstEmitter().emit(
        _value(const <ZorphyContractFieldSpec>[]),
      );

      expect(emitted, isNot(contains('isolates every field in ==, hashCode')));
      expect(
        emitted,
        isNot(contains('seeds deterministic, list-agreeing mock fixtures')),
      );
    },
  );

  test('the isolation group keeps its baseline declaration', () {
    final emitted = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[plain]),
    );

    expect(
      RegExp('final baseline = ').allMatches(emitted).length,
      equals(3),
      reason:
          'the round-trip, isolation and bad-wire groups each declare their own '
          'baseline',
    );
    expect(
      emitted,
      contains('isolates every field in ==, hashCode and copyWith'),
    );
  });

  test('nullable-clear rows follow isNullable and supportsNullableClear', () {
    const nullable = ZorphyContractFieldSpec(
      name: 'note',
      dartTypeSource: 'String?',
      typeKind: ContractFieldTypeKind.string,
      isNullable: true,
    );

    final clears = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[nullable]),
    );
    final noClear = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[nullable], supportsNullableClear: false),
    );
    final nonNullable = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[plain]),
    );

    expect(clears, contains('final cleared0 ='));
    expect(clears, contains('cleared0.note, isNull'));
    expect(noClear, isNot(contains('final cleared0 =')));
    expect(nonNullable, isNot(contains('final cleared0 =')));
  });

  test('nullable absence rows keep both removed and null shapes', () {
    const nullable = ZorphyContractFieldSpec(
      name: 'note',
      dartTypeSource: 'String?',
      typeKind: ContractFieldTypeKind.string,
      isNullable: true,
    );
    final emitted = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[nullable]),
    );

    expect(emitted, contains("omittedNullable_0Wire.remove('note')"));
    expect(emitted, contains("nullNullable_0Wire['note'] = null;"));
    expect(
      emitted,
      contains('expect(nullNullable_0.valueOrNull?.note, isNull);'),
    );
  });

  test('map-entry rows are emitted only for rejectable map fields', () {
    const keySpec = ZorphyContractFieldSpec(
      name: 'key',
      dartTypeSource: 'String',
      typeKind: ContractFieldTypeKind.string,
    );
    const intValue = ZorphyContractFieldSpec(
      name: 'value',
      dartTypeSource: 'int',
      typeKind: ContractFieldTypeKind.int,
    );
    const rejectable = ZorphyContractFieldSpec(
      name: 'counts',
      dartTypeSource: 'Map<String, int>',
      typeKind: ContractFieldTypeKind.map,
      keyType: keySpec,
      elementType: intValue,
    );
    const title = 'names the offending entry path inside a map-typed field';

    expect(
      ContractTestAstEmitter().emit(
        _value(<ZorphyContractFieldSpec>[rejectable]),
      ),
      contains(title),
    );
    expect(
      ContractTestAstEmitter().emit(_value(<ZorphyContractFieldSpec>[plain])),
      isNot(contains(title)),
    );
  });

  test('descriptor rows follow archetype kind and field presence', () {
    const title = 'describes every field with its own wire key and pointer';
    final entity = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[
        plain,
      ], kind: ZorphyArchetypeKind.entity),
    );
    final value = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[plain]),
    );
    final union = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[plain], kind: ZorphyArchetypeKind.union),
    );
    final empty = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[]),
    );

    expect(entity, contains(title));
    expect(value, contains(title));
    expect(union, isNot(contains(title)));
    expect(empty, isNot(contains(title)));
  });
  test('a uint8List field gets a byte-list sample and round-trips', () {
    final emitted = ContractTestAstEmitter().emit(
      _value(<ZorphyContractFieldSpec>[
        const ZorphyContractFieldSpec(
          name: 'bytes',
          dartTypeSource: 'Uint8List',
          typeKind: ContractFieldTypeKind.uint8List,
        ),
      ]),
    );
    // The synthesizer emits a real Uint8List sample (not an `object` string),
    // so the field participates in ==/hashCode/copyWith and the round-trip.
    expect(emitted, contains('Uint8List.fromList'));
    expect(emitted, contains('final trusted ='));
    expect(emitted, contains("'bytes'"));
  });

  group('issue 1472: intent digest map and state mock gate', () {
    test('an intent digest map excludes an includeInDigest:false field with no identity', () {
      final generated = ContractTestAstEmitter().emit(
        _intentSpec(<ZorphyContractFieldSpec>[
          const ZorphyContractFieldSpec(
            name: 'target',
            dartTypeSource: 'String',
            typeKind: ContractFieldTypeKind.string,
          ),
          const ZorphyContractFieldSpec(
            name: 'refreshToken',
            dartTypeSource: 'String',
            typeKind: ContractFieldTypeKind.string,
            includeInDigest: false,
          ),
        ]),
      );
      // The map the generated `intentDigest()` is compared against must carry
      // the digesting field and omit the excluded one, or the emitted
      // expectation is false on correct code (review finding, PR #1472).
      expect(generated, contains("'target': baseline.toWire()['target']"));
      expect(
        generated,
        isNot(contains("'refreshToken': baseline.toWire()['refreshToken']")),
      );
    });

    test('an intent digest map intersects a declared identity with the digest predicate', () {
      final generated = ContractTestAstEmitter().emit(
        _intentSpec(
          <ZorphyContractFieldSpec>[
            const ZorphyContractFieldSpec(
              name: 'target',
              dartTypeSource: 'String',
              typeKind: ContractFieldTypeKind.string,
            ),
            const ZorphyContractFieldSpec(
              name: 'refreshToken',
              dartTypeSource: 'String',
              typeKind: ContractFieldTypeKind.string,
              includeInDigest: false,
            ),
          ],
          digestFieldNames: const <String>['target', 'refreshToken'],
        ),
      );
      // The identity names refreshToken, but the field does not digest — the
      // map must still exclude it, the way the generated digest does.
      expect(generated, contains("'target': baseline.toWire()['target']"));
      expect(
        generated,
        isNot(contains("'refreshToken': baseline.toWire()['refreshToken']")),
      );
    });

    test('a state emits the deterministic mock row', () {
      final generated = ContractTestAstEmitter().emit(_stateSpec());
      // The composer emits `<Name>MockData` for state, so the mock row is
      // valid coverage there — the gate must not drop it (review finding,
      // PR #1472).
      expect(
        generated,
        contains('seeds deterministic, list-agreeing mock fixtures'),
      );
    });
  });
}
