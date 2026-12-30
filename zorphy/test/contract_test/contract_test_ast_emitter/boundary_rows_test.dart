// Paired test for
// `lib/src/contract_test/contract_test_ast_emitter/boundary_rows.dart`.
//
// Every boundary row corrupts a wire copy and pins the exact reported path;
// the nullable-absence rows pin that BOTH shapes of an absent nullable key
// (removed and explicit null) are a success, never a violation.

import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

void main() {
  const sequence = ZorphyContractFieldSpec(
    name: 'sequence',
    dartTypeSource: 'int',
    typeKind: ContractFieldTypeKind.int,
  );
  const traceId = ZorphyContractFieldSpec(
    name: 'traceId',
    dartTypeSource: 'String?',
    typeKind: ContractFieldTypeKind.string,
    isNullable: true,
  );

  final emitted = ContractTestAstEmitter().emit(
    const ZorphyContractSpec(
      sourceLibraryUri: 'package:sample/record.dart',
      archetypeName: 'Record',
      kind: ZorphyArchetypeKind.value,
      variants: <ZorphyContractVariantSpec>[
        ZorphyContractVariantSpec(
          concreteClassName: 'Record',
          fields: <ZorphyContractFieldSpec>[sequence, traceId],
          pointerPaths: <String>['/sequence', '/traceId'],
        ),
      ],
    ),
  );

  test('a bad field row copies the wire and pins the pointer', () {
    expect(
      emitted,
      contains('final bad0Wire = Map<String, Object?>.of(validWire);'),
    );
    expect(emitted, contains("bad0Wire['sequence'] = Object();"));
    expect(emitted, contains('final bad0 = Record.fromWire(bad0Wire);'));
    expect(emitted, contains('expect(bad0.isOk, isFalse);'));
    expect(emitted, contains('bad0.getOrThrow'));
    expect(emitted, contains('throwsStateError'));
    expect(emitted, contains('violations.any'));
    // Pin the violation predicate so a cleared/rebuilt list in the row cannot
    // slip through (L62). The emitter formats the closure across lines.
    expect(emitted, contains("v.path == '/sequence'"));
    expect(emitted, contains('v.expected.isNotEmpty'));
  });

  test('both shapes of an absent nullable key decode to null', () {
    expect(emitted, contains("omittedNullable_1Wire.remove('traceId');"));
    expect(emitted, contains("nullNullable_1Wire['traceId'] = null;"));
    expect(
      emitted,
      contains('expect(omittedNullable_1.valueOrNull?.traceId, isNull);'),
    );
    expect(
      emitted,
      contains('expect(nullNullable_1.valueOrNull?.traceId, isNull);'),
    );
    expect(emitted, contains('expect(omittedNullable_1.isOk, isTrue);'));
    expect(emitted, contains('expect(nullNullable_1.isOk, isTrue);'));
  });

  test(r'a $type wireName null-row key is escaped, not a bare interpolation (zorphy#1518)', () {
    // Regression: the null-row key went through raw-less literalString, so a
    // $type wire name was emitted as a live interpolation and the generated
    // test did not compile. It must now be escaped via _string.
    final emitted = ContractTestAstEmitter().emit(
      const ZorphyContractSpec(
        sourceLibraryUri: 'package:sample/escaping.dart',
        archetypeName: 'Escaping',
        kind: ZorphyArchetypeKind.value,
        variants: [
          ZorphyContractVariantSpec(
            concreteClassName: 'Escaping',
            fields: [
              ZorphyContractFieldSpec(
                name: 'type',
                wireKey: r'$type',
                dartTypeSource: 'String?',
                typeKind: ContractFieldTypeKind.string,
                isNullable: true,
              ),
            ],
            pointerPaths: <String>['/type'],
          ),
        ],
      ),
    );
    expect(
      emitted,
      contains(r"'\$type'] = null;"),
      reason:
          r'the $type null-row key must be escaped, not a bare interpolation',
    );
    expect(
      emitted,
      isNot(contains(r"'$type'] = null;")),
      reason: r'the null-row key must not be a bare interpolation',
    );
  });
}
