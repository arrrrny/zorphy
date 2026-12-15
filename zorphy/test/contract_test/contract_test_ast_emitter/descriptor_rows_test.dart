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
}
