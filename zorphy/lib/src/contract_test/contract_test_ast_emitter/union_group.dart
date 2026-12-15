part of '../contract_test_ast_emitter.dart';

extension _ContractUnionGroup on ContractTestAstEmitter {
  Code _unionGroup(ZorphyContractSpec spec) {
    // A discriminator row needs one member the suite can actually build; a
    // union whose members all hold an unsynthesizable required field still gets
    // per-variant groups, it just cannot build a body to corrupt here.
    final buildable = spec.variants
        .where(_samples.canInstantiate)
        .toList(growable: false);
    final first = buildable.isEmpty ? spec.variants.first : buildable.first;

    final statements = <Code>[
      if (buildable.isEmpty)
        ..._boundaryErrRows(
          targetClass: spec.archetypeName,
          resultVar: 'missingDisc',
          wireVar: 'emptyWire',
          expectedPath: '/${spec.discriminatorKey}',
        )
      else ...<Code>[
        declareFinal('validWire')
            .assign(
              _samples
                  .buildFromTrusted(first, useMutated: false)
                  .property('toWire')
                  .call(const <Expression>[]),
            )
            .statement,
        ..._boundaryErrRows(
          targetClass: spec.archetypeName,
          resultVar: 'missingDisc',
          wireVar: 'validWire',
          removeKey: spec.discriminatorKey,
          expectedPath: '/${spec.discriminatorKey}',
        ),
        ..._boundaryErrRows(
          targetClass: spec.archetypeName,
          resultVar: 'unknownDisc',
          wireVar: 'validWire',
          setKey: spec.discriminatorKey,
          setValue: literalString('__unknown_variant__'),
          expectedPath: '/${spec.discriminatorKey}',
        ),
      ],
      if (buildable.isEmpty)
        declareFinal('emptyWire').assign(_emptyWireMap()).statement,
    ];

    for (var i = 0; i < buildable.length; i++) {
      statements.add(
        declareFinal('variant$i')
            .assign(
              _samples.buildFromTrusted(
                buildable[i],
                useMutated: false,
                salt: i * 10,
              ),
            )
            .statement,
      );
    }
    for (var i = 0; i < buildable.length; i++) {
      for (var j = i + 1; j < buildable.length; j++) {
        statements.add(
          refer('expect').call(<Expression>[
            refer('variant$i'),
            refer('isNot').call(<Expression>[
              refer('equals').call(<Expression>[refer('variant$j')]),
            ]),
          ]).statement,
        );
      }
    }

    return _group('${spec.archetypeName} union contract', [
      _test(
        'rejects a missing or unknown `${spec.discriminatorKey}` discriminator',
        statements,
      ),
    ]);
  }

  /// One `expect` row per pointer: `resolvePath` must answer with a lens whose
  /// `path` is exactly the pointer, which is what a `arith.div` mutant in the
  /// pointer splitter breaks.
  List<Code> _pointerRows(String cls, List<String> pointers) => <Code>[
    for (final pointer in pointers) ...<Code>[
      declareFinal(_lensVar(pointer))
          .assign(
            refer(cls)
                .property('resolvePath')
                .call(<Expression>[literalString(pointer)]),
          )
          .statement,
      _expect(refer(_lensVar(pointer)), refer('isNotNull')),
      _expect(
        refer(_lensVar(pointer)).nullChecked.property('path'),
        refer('equals').call(<Expression>[literalString(pointer)]),
      ),
    ],
  ];
}
