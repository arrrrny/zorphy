import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

/// The contract-test spec data model: the new `uint8List` kind, the `state`/
/// `intent` archetype kinds, and the intent metadata (`digestFieldNames`,
/// `replaySafe`, `intentName`) the extractor carries and the emitter reads.
void main() {
  group('ZorphyContractSpec (issue 1454)', () {
    test('ContractFieldTypeKind carries uint8List alongside bigInt', () {
      expect(
        ContractFieldTypeKind.values.contains(ContractFieldTypeKind.uint8List),
        isTrue,
      );
      expect(
        ContractFieldTypeKind.values.contains(ContractFieldTypeKind.bigInt),
        isTrue,
      );
    });

    test('ZorphyArchetypeKind carries state and intent', () {
      expect(
        ZorphyArchetypeKind.values,
        containsAll(<ZorphyArchetypeKind>[
          ZorphyArchetypeKind.value,
          ZorphyArchetypeKind.entity,
          ZorphyArchetypeKind.union,
          ZorphyArchetypeKind.state,
          ZorphyArchetypeKind.intent,
        ]),
      );
    });

    test(
      'an intent spec carries its digest field set, replaySafe and name',
      () {
        const spec = ZorphyContractSpec(
          sourceLibraryUri: 'package:sample_pkg/lib/src/intent.dart',
          archetypeName: 'ZfaRefreshIntent',
          kind: ZorphyArchetypeKind.intent,
          discriminatorKey: 'kind',
          digestFieldNames: <String>['target'],
          replaySafe: false,
          intentName: 'RefreshSession',
          variants: <ZorphyContractVariantSpec>[
            ZorphyContractVariantSpec(
              concreteClassName: 'ZfaRefreshIntent',
              fields: <ZorphyContractFieldSpec>[
                ZorphyContractFieldSpec(
                  name: 'target',
                  dartTypeSource: 'String',
                  typeKind: ContractFieldTypeKind.string,
                ),
              ],
              pointerPaths: <String>['/target'],
            ),
          ],
        );
        expect(spec.kind, equals(ZorphyArchetypeKind.intent));
        expect(spec.digestFieldNames, equals(<String>['target']));
        expect(spec.replaySafe, isFalse);
        expect(spec.intentName, equals('RefreshSession'));
      },
    );

    test('a non-intent spec defaults the intent metadata to empty/null', () {
      const spec = ZorphyContractSpec(
        sourceLibraryUri: 'package:sample_pkg/lib/src/value.dart',
        archetypeName: 'ZfaValue',
        kind: ZorphyArchetypeKind.value,
        variants: <ZorphyContractVariantSpec>[
          ZorphyContractVariantSpec(
            concreteClassName: 'ZfaValue',
            fields: <ZorphyContractFieldSpec>[],
            pointerPaths: <String>[],
          ),
        ],
      );
      expect(spec.digestFieldNames, isEmpty);
      expect(spec.replaySafe, isNull);
      expect(spec.intentName, isNull);
    });
  });
}
