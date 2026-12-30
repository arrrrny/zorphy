// Paired test for
// `lib/src/contract_test/contract_test_ast_emitter/union_group.dart`.
//
// The union group is the only row that corrupts the DISCRIMINATOR: a missing
// key, an unknown value, and a pairwise separation of every buildable variant.
// Each branch is decided from the sample builder's `canInstantiate`, so the
// empty-buildable fallback is a real path, not dead code.

import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

ZorphyContractVariantSpec _variant(String cls, {String type = 'int'}) =>
    ZorphyContractVariantSpec(
      concreteClassName: cls,
      fields: <ZorphyContractFieldSpec>[
        ZorphyContractFieldSpec(
          name: 'value',
          dartTypeSource: type,
          typeKind: type == 'int'
              ? ContractFieldTypeKind.int
              : ContractFieldTypeKind.nestedZorphy,
        ),
      ],
      pointerPaths: <String>['/value'],
    );

ZorphyContractSpec _union(List<ZorphyContractVariantSpec> variants) =>
    ZorphyContractSpec(
      sourceLibraryUri: 'package:sample/shape.dart',
      archetypeName: r'$Shape',
      kind: ZorphyArchetypeKind.union,
      variants: variants,
    );

void main() {
  final unionPath = RegExp(RegExp.escape(r"v.path == '/\$type'"));

  test('pins the missing and unknown discriminator rows', () {
    final emitted = ContractTestAstEmitter().emit(
      _union(<ZorphyContractVariantSpec>[
        _variant('Circle'),
        _variant('Square'),
      ]),
    );

    expect(emitted, contains('final missingDiscWire'));
    expect(emitted, contains("missingDiscWire.remove('\\\$type');"));
    expect(emitted, contains('final unknownDiscWire'));
    expect(emitted, contains('final unknownDisc ='));
    expect(emitted, contains("'__unknown_variant__'"));
    expect(unionPath.allMatches(emitted).length, 2);
  });

  test('an unbuildable union decodes an empty wire from its first variant', () {
    // Both variants hold a class the suite cannot synthesize, so `buildable`
    // is empty: the group falls back to `spec.variants.first` for the target
    // class and pins one empty-wire decode instead of a per-variant baseline.
    final emitted = ContractTestAstEmitter().emit(
      _union(<ZorphyContractVariantSpec>[
        _variant('Broken', type: 'AppFailure'),
        _variant('AlsoBroken', type: 'AppFailure'),
      ]),
    );

    expect(RegExp('final missingDisc =').allMatches(emitted).length, 1);
    expect(emitted, contains(r'$Shape.fromWire(missingDiscWire)'));
    expect(emitted, contains('final emptyWire = <String, Object?>{};'));
    expect(emitted, isNot(contains('unknownDisc')));
    // The empty branch's missing-disc row pins the discriminator path. Without
    // this the line-19 expectedPath mutant (`/` -> `*`) ships a generated test
    // expecting `*type` and no assertion catches it (#1373).
    expect(emitted, contains(r"v.path == '/\$type'"));
  });

  test('separates every pair of buildable variants by its salt', () {
    final emitted = ContractTestAstEmitter().emit(
      _union(<ZorphyContractVariantSpec>[
        _variant('Circle'),
        _variant('Square'),
        _variant('Triangle'),
      ]),
    );
    final tokens = emitted.replaceAll(RegExp(r'\s+'), ' ');

    for (var i = 0; i < 3; i++) {
      expect(emitted, contains('final variant$i ='));
    }
    // C(3, 2) pairwise inequality rows.
    for (final pair in const <List<int>>[
      <int>[0, 1],
      <int>[0, 2],
      <int>[1, 2],
    ]) {
      expect(
        tokens,
        contains(
          'expect(variant${pair[0]}, isNot(equals(variant${pair[1]})));',
        ),
        reason: 'variant${pair[0]} vs variant${pair[1]}',
      );
    }
  });

  test('pins the per-variant salt baseline', () {
    // The salt is `i * 10` and the sample builder emits it as the variant
    // value (100 + salt). Pinning the emitted values kills the line-57
    // negation mutant (`i * -10` -> 100/90/80) and the division mutant
    // (`i / 10` -> 100/100/100), which the pairwise separation alone does
    // not catch because negative or zero salts still separate (#1373).
    final emitted = ContractTestAstEmitter().emit(
      _union(<ZorphyContractVariantSpec>[
        _variant('Circle'),
        _variant('Square'),
        _variant('Triangle'),
      ]),
    );

    expect(
      emitted,
      contains('final variant0 = Circle.fromTrusted(value: 100)'),
    );
    expect(
      emitted,
      contains('final variant1 = Square.fromTrusted(value: 110)'),
    );
    expect(
      emitted,
      contains('final variant2 = Triangle.fromTrusted(value: 120)'),
    );
  });
}
