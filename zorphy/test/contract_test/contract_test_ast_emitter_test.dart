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
  const variant = ZorphyContractVariantSpec(
    concreteClassName: 'ZfaWalRecord',
    fields: <ZorphyContractFieldSpec>[
      sequence,
      intentName,
      replaySafe,
      traceId,
    ],
    pointerPaths: <String>[
      '/sequence',
      '/intentName',
      '/replaySafe',
      '/traceId',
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
      expect(emitted, contains("lens_sequence!.path"));
    });

    test('clears nullable fields unconditionally', () {
      expect(emitted, contains('copyWith(traceId: null)'));
      expect(emitted, contains('isNull'));
    });

    test('keeps the emitted file free of dynamic', () {
      expect(emitted, isNot(contains('dynamic')));
    });

    test('is deterministic', () {
      expect(ContractTestAstEmitter().emit(spec), emitted);
    });
  });
}
