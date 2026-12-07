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
  });
}
