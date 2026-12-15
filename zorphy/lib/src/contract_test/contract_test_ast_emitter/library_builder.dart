part of '../contract_test_ast_emitter.dart';

extension _ContractLibraryBuilder on ContractTestAstEmitter {
  Library buildMergedLibrary(List<ZorphyContractSpec> specs) {
    final imports = <String>{
      'package:test/test.dart',
      'package:zorphy_annotation/zorphy_annotation.dart',
      for (final spec in specs) ...<String>[
        spec.sourceLibraryUri,
        ...spec.extraImports,
      ],
    }.toList(growable: false)..sort();

    final statements = <Code>[
      for (final spec in specs) ...<Code>[
        if (spec.kind == ZorphyArchetypeKind.union && spec.variants.length > 1)
          _unionGroup(spec),
        for (final variant in spec.variants) _variantGroup(spec, variant),
      ],
    ];

    return Library(
      (b) => b
        ..comments.addAll(const <String>[
          'GENERATED CONTRACT TEST - DO NOT MODIFY BY HAND.',
          'Kills ==, !=, hashCode, copyWith, toWire/fromWire BoundaryErr and '
              'resolvePath mutants in the generated part.',
        ])
        ..directives.addAll(imports.map(Directive.import))
        ..body.add(
          Method(
            (m) => m
              ..name = 'main'
              ..returns = refer('void')
              ..body = Block((blk) => blk..statements.addAll(statements)),
          ),
        ),
    );
  }
}
