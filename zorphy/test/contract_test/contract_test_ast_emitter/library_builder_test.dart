// Paired test for
// `lib/src/contract_test/contract_test_ast_emitter/library_builder.dart`.
//
// `emitAll` is the multi-spec entry point: it merges every archetype's groups
// into one `main()` and one sorted, deduplicated import list. A per-spec
// emitter would pass the single-spec suite and still emit duplicate imports
// (an analyzer error) the day a library declares two archetypes.

import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

void main() {
  const field = ZorphyContractFieldSpec(
    name: 'id',
    dartTypeSource: 'String',
    typeKind: ContractFieldTypeKind.string,
  );

  const pointSpec = ZorphyContractSpec(
    sourceLibraryUri: 'package:sample/point.dart',
    archetypeName: 'Point',
    kind: ZorphyArchetypeKind.value,
    extraImports: <String>['package:sample/extra.dart'],
    variants: <ZorphyContractVariantSpec>[
      ZorphyContractVariantSpec(
        concreteClassName: 'Point',
        fields: <ZorphyContractFieldSpec>[field],
        pointerPaths: <String>['/id'],
      ),
    ],
  );

  const singleVariantUnion = ZorphyContractSpec(
    sourceLibraryUri: 'package:sample/shape.dart',
    archetypeName: r'$Shape',
    kind: ZorphyArchetypeKind.union,
    variants: <ZorphyContractVariantSpec>[
      ZorphyContractVariantSpec(
        concreteClassName: 'Circle',
        fields: <ZorphyContractFieldSpec>[field],
        pointerPaths: <String>['/id'],
      ),
    ],
  );

  test('emitAll merges every spec into one sorted import list', () {
    final emitted = ContractTestAstEmitter().emitAll(<ZorphyContractSpec>[
      pointSpec,
      singleVariantUnion,
    ]);
    final imports = RegExp(
      r"^import '([^']+)';$",
      multiLine: true,
    ).allMatches(emitted).map((m) => m.group(1)!).toList();

    expect(imports, <String>[
      'package:sample/extra.dart',
      'package:sample/point.dart',
      'package:sample/shape.dart',
      'package:test/test.dart',
      'package:zorphy_annotation/zorphy_annotation.dart',
    ]);
    expect(imports.toSet().length, imports.length, reason: 'no duplicates');
  });

  test('emitAll emits one group per archetype and one main', () {
    final emitted = ContractTestAstEmitter().emitAll(<ZorphyContractSpec>[
      pointSpec,
      singleVariantUnion,
    ]);

    expect(RegExp('void main\\(\\)').allMatches(emitted).length, 1);
    expect(emitted, contains('Point generated contract'));
    expect(emitted, contains('Circle generated contract'));
  });

  test('a single-variant union gets no union group', () {
    // The union group compares variants pairwise; with one variant there is
    // nothing to compare, so `buildMergedLibrary` emits only the variant group.
    final emitted = ContractTestAstEmitter().emitAll(<ZorphyContractSpec>[
      singleVariantUnion,
    ]);

    expect(emitted, isNot(contains('union contract')));
    expect(emitted, contains('Circle generated contract'));
  });
}
