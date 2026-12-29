// Paired test for
// `lib/src/contract_test/contract_test_ast_emitter/descriptor_rows.dart`.
//
// The descriptor rows are the only ones that read a field's NAME, JSON key and
// pointer back out of the generated `<Name>Fields` registry, and the mock rows
// are the only ones that pin seed determinism and list agreement.

import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

void main() {
  const renamed = ZorphyContractFieldSpec(
    name: 'sequence',
    wireKey: 'seq',
    pointerPath: '/seq',
    dartTypeSource: 'int',
    typeKind: ContractFieldTypeKind.int,
  );
  const flag = ZorphyContractFieldSpec(
    name: 'flag',
    dartTypeSource: 'bool',
    typeKind: ContractFieldTypeKind.bool,
  );

  ZorphyContractSpec spec(List<ZorphyContractFieldSpec> fields) =>
      ZorphyContractSpec(
        sourceLibraryUri: 'package:sample/record.dart',
        archetypeName: 'Record',
        kind: ZorphyArchetypeKind.value,
        variants: <ZorphyContractVariantSpec>[
          ZorphyContractVariantSpec(
            concreteClassName: 'Record',
            fields: fields,
            pointerPaths: <String>[for (final f in fields) f.pointerPath],
          ),
        ],
      );

  test('a descriptor row reads the wire key and pointer, not the name', () {
    final emitted = ContractTestAstEmitter().emit(
      spec(<ZorphyContractFieldSpec>[renamed]),
    );

    expect(
      emitted,
      contains("expect(RecordFields.sequence.name, equals('sequence'));"),
    );
    expect(
      emitted,
      contains("expect(RecordFields.sequence.jsonKey, equals('seq'));"),
    );
    expect(
      emitted,
      contains("expect(RecordFields.sequence.pointer, equals('/seq'));"),
    );
    expect(emitted, contains('RecordFields.all.length'));
    expect(emitted, contains('RecordFields.all.first.name'));
    expect(emitted, contains('RecordFields.all.map((f) => f.name).toSet()'));
  });

  test('mock rows pin list agreement for every index', () {
    final emitted = ContractTestAstEmitter().emit(
      spec(<ZorphyContractFieldSpec>[renamed, flag]),
    );

    expect(
      emitted,
      contains('final seededOnce = RecordMockData.single(seed: 3);'),
    );
    expect(emitted, contains('RecordMockData.list(count: 4)'));
    for (var i = 0; i < 4; i++) {
      expect(
        emitted,
        contains(
          'expect(seededList.elementAt($i), equals(RecordMockData.single(seed: $i)));',
        ),
        reason: 'index $i',
      );
    }
  });

  test('the seed-variance row follows the seed-varying kinds', () {
    // `int` varies with the seed, `bool` does not: one row each, decided per
    // variant by `variesBySeed`.
    final varying = ContractTestAstEmitter().emit(
      spec(<ZorphyContractFieldSpec>[renamed]),
    );
    final fixed = ContractTestAstEmitter().emit(
      spec(<ZorphyContractFieldSpec>[flag]),
    );
    final variance = RegExp(
      r'isNot\(equals\(RecordMockData\.single\(seed: 9\)\)\)',
    );

    expect(varying, contains(variance));
    expect(fixed, isNot(contains(variance)));
  });

  test('seed variance covers double, num and multi-value enums', () {
    const doubleField = ZorphyContractFieldSpec(
      name: 'ratio',
      dartTypeSource: 'double',
      typeKind: ContractFieldTypeKind.double,
    );
    const numField = ZorphyContractFieldSpec(
      name: 'amount',
      dartTypeSource: 'num',
      typeKind: ContractFieldTypeKind.num,
    );
    const multiEnum = ZorphyContractFieldSpec(
      name: 'mode',
      dartTypeSource: 'Mode',
      typeKind: ContractFieldTypeKind.enumType,
      enumValues: <String>['a', 'b'],
    );
    const singleEnum = ZorphyContractFieldSpec(
      name: 'solo',
      dartTypeSource: 'Solo',
      typeKind: ContractFieldTypeKind.enumType,
      enumValues: <String>['only'],
    );
    const dateField = ZorphyContractFieldSpec(
      name: 'at',
      dartTypeSource: 'DateTime',
      typeKind: ContractFieldTypeKind.dateTime,
    );
    final variance = RegExp(
      r'isNot\(equals\(RecordMockData\.single\(seed: 9\)\)\)',
    );

    expect(
      ContractTestAstEmitter().emit(
        spec(<ZorphyContractFieldSpec>[doubleField]),
      ),
      contains(variance),
    );
    expect(
      ContractTestAstEmitter().emit(spec(<ZorphyContractFieldSpec>[numField])),
      contains(variance),
    );
    expect(
      ContractTestAstEmitter().emit(spec(<ZorphyContractFieldSpec>[multiEnum])),
      contains(variance),
    );
    expect(
      ContractTestAstEmitter().emit(
        spec(<ZorphyContractFieldSpec>[singleEnum]),
      ),
      isNot(contains(variance)),
    );
    expect(
      ContractTestAstEmitter().emit(spec(<ZorphyContractFieldSpec>[dateField])),
      isNot(contains(variance)),
    );
  });

  test('map-entry rows follow the rejectability predicate', () {
    const keySpec = ZorphyContractFieldSpec(
      name: 'key',
      dartTypeSource: 'String',
      typeKind: ContractFieldTypeKind.string,
    );
    const intKey = ZorphyContractFieldSpec(
      name: 'key',
      dartTypeSource: 'int',
      typeKind: ContractFieldTypeKind.int,
    );
    const intValue = ZorphyContractFieldSpec(
      name: 'value',
      dartTypeSource: 'int',
      typeKind: ContractFieldTypeKind.int,
    );
    const objectValue = ZorphyContractFieldSpec(
      name: 'value',
      dartTypeSource: 'Object?',
      typeKind: ContractFieldTypeKind.object,
    );
    const rejectable = ZorphyContractFieldSpec(
      name: 'counts',
      dartTypeSource: 'Map<String, int>',
      typeKind: ContractFieldTypeKind.map,
      keyType: keySpec,
      elementType: intValue,
    );
    const nullKey = ZorphyContractFieldSpec(
      name: 'scores',
      dartTypeSource: 'Map<Object?, int>',
      typeKind: ContractFieldTypeKind.map,
      elementType: intValue,
    );
    const nonStringKey = ZorphyContractFieldSpec(
      name: 'byId',
      dartTypeSource: 'Map<int, int>',
      typeKind: ContractFieldTypeKind.map,
      keyType: intKey,
      elementType: intValue,
    );
    const objectMap = ZorphyContractFieldSpec(
      name: 'raw',
      dartTypeSource: 'Map<String, Object?>',
      typeKind: ContractFieldTypeKind.map,
      keyType: keySpec,
      elementType: objectValue,
    );
    const listOfInt = ZorphyContractFieldSpec(
      name: 'items',
      dartTypeSource: 'List<int>',
      typeKind: ContractFieldTypeKind.list,
      elementType: intValue,
    );
    const title = 'names the offending entry path inside a map-typed field';
    String emit(ZorphyContractFieldSpec field) =>
        ContractTestAstEmitter().emit(spec(<ZorphyContractFieldSpec>[field]));

    expect(emit(rejectable), contains(title));
    expect(emit(rejectable), contains("badEntry0Wire['counts'] ="));
    expect(emit(nullKey), contains(title));
    expect(emit(nonStringKey), isNot(contains(title)));
    expect(emit(objectMap), isNot(contains(title)));
    expect(emit(listOfInt), isNot(contains(title)));
  });
}
