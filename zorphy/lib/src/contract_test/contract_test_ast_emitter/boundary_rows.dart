part of '../contract_test_ast_emitter.dart';

extension _ContractBoundaryRows on ContractTestAstEmitter {
  /// Prepares a mutated wire copy, decodes it, and pins the `BoundaryErr`.
  ///
  /// The copy is declared and index-assigned as statements: code_builder has no
  /// rendered form for a cascade index set (`..[]=(k, v)` is not valid Dart), so
  /// `map[key] = value` is emitted as its own statement.
  List<Code> _boundaryErrRows({
    required String targetClass,
    required String resultVar,
    required String wireVar,
    required String expectedPath,
    String? removeKey,
    String? setKey,
    Expression? setValue,
  }) {
    final copyVar = '${resultVar}Wire';
    final prepare = <Code>[
      declareFinal(copyVar).assign(_wireCopy(wireVar)).statement,
      if (removeKey != null)
        refer(copyVar)
            .property('remove')
            .call(<Expression>[_string(removeKey)])
            .statement,
      if (setKey != null && setValue != null)
        refer(copyVar).index(_string(setKey)).assign(setValue).statement,
    ];

    final errType = TypeReference(
      (t) => t
        ..symbol = 'BoundaryErr'
        ..types.add(refer(targetClass)),
    );
    final violationParam = Parameter(
      (p) => p
        ..name = 'v'
        ..type = refer('FieldViolation'),
    );

    return <Code>[
      ...prepare,
      declareFinal(resultVar)
          .assign(
            refer(targetClass)
                .property('fromWire')
                .call(<Expression>[refer(copyVar)]),
          )
          .statement,
      _expect(refer(resultVar).property('isOk'), refer('isFalse')),
      _expect(
        refer(resultVar),
        refer('isA').call(
          const <Expression>[],
          const <String, Expression>{},
          <Reference>[errType],
        ),
      ),
      _expect(
        refer(
          resultVar,
        ).asA(errType).property('violations').property('any').call(<Expression>[
          Method(
            (m) => m
              ..requiredParameters.add(violationParam)
              ..body = refer('v')
                  .property('path')
                  .equalTo(_string(expectedPath))
                  // `FieldViolation` carries no prose `message`: the diagnostic
                  // is the `expected`/`actual` pair, so both are pinned.
                  .and(refer('v').property('expected').property('isNotEmpty'))
                  .and(refer('v').property('actual').property('isNotEmpty'))
                  .code,
          ).closure,
        ]),
        refer('isTrue'),
      ),
      // A failing decode must never hand back a value.
      _expect(
        Method(
          (m) =>
              m
                ..body = refer(resultVar)
                    .property('getOrThrow')
                    .call(const <Expression>[])
                    .code,
        ).closure,
        refer('throwsStateError'),
      ),
    ];
  }

  /// Pins that [field] on a nullable property round-trips to `null` without a
  /// violation, whether the key is omitted or explicitly `null`.
  ///
  /// The generated `fromWire` guards the cast with `if (raw_x != null)`, so both
  /// shapes are legal and leave the field null — asserting either an error or
  /// a non-null default here would be a false contract.
  List<Code> _nullableAbsenceRows({
    required String targetClass,
    required String resultVar,
    required String wireVar,
    required String fieldName,
    required String wireKey,
    String? removeKey,
    bool setNull = false,
  }) {
    final copyVar = '${resultVar}Wire';
    return <Code>[
      declareFinal(copyVar).assign(_wireCopy(wireVar)).statement,
      if (removeKey != null)
        refer(copyVar)
            .property('remove')
            .call(<Expression>[_string(removeKey)])
            .statement,
      if (setNull)
        refer(copyVar)
            .index(literalString(wireKey))
            .assign(literalNull)
            .statement,
      declareFinal(resultVar)
          .assign(
            refer(targetClass)
                .property('fromWire')
                .call(<Expression>[refer(copyVar)]),
          )
          .statement,
      _expect(refer(resultVar).property('isOk'), refer('isTrue')),
      _expect(
        refer(resultVar).property('valueOrNull').nullSafeProperty(fieldName),
        refer('isNull'),
      ),
    ];
  }

  /// `Map<String, Object?>.of(<source>)`.
  Expression _wireCopy(String sourceVar) => TypeReference(
    (t) => t
      ..symbol = 'Map'
      ..types.addAll(<Reference>[
        refer('String'),
        TypeReference(
          (o) => o
            ..symbol = 'Object'
            ..isNullable = true,
        ),
      ]),
  ).newInstanceNamed('of', <Expression>[refer(sourceVar)]);
}
