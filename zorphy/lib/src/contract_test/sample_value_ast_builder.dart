import 'package:code_builder/code_builder.dart';

import 'zorphy_contract_spec.dart';

/// A baseline and a mutated value for one field: equal-typed, unequal-valued.
final class SampleExpressionPair {
  final Expression baseline;
  final Expression mutated;

  const SampleExpressionPair({required this.baseline, required this.mutated});
}

/// Synthesizes deterministic sample values as pure `code_builder` AST.
///
/// Two properties matter for the emitted contract test:
///  * `baseline` and `mutated` are the *same type* and never equal — otherwise
///    the `==` / `hashCode` / `copyWith` rows prove nothing;
///  * the construction is `ConcreteClass.fromTrusted(field: value, ...)`, which
///    is the real named-parameter constructor the generator emits. A positional
///    wire-map call does not compile against it.
final class SampleValueAstBuilder {
  const SampleValueAstBuilder();

  SampleExpressionPair buildPair(
    ZorphyContractFieldSpec field, {
    int salt = 0,
    Set<String> activeTypes = const <String>{},
  }) => switch (field.typeKind) {
    ContractFieldTypeKind.string => SampleExpressionPair(
      baseline: literalString('${field.name}-alpha-$salt'),
      mutated: literalString('${field.name}-beta-${salt + 1}'),
    ),
    ContractFieldTypeKind.int => SampleExpressionPair(
      baseline: literalNum(100 + salt),
      mutated: literalNum(200 + salt),
    ),
    ContractFieldTypeKind.double => SampleExpressionPair(
      baseline: literalNum(1.5 + salt),
      mutated: literalNum(9.75 + salt),
    ),
    ContractFieldTypeKind.num => SampleExpressionPair(
      baseline: literalNum(42 + salt),
      mutated: literalNum(84.5 + salt),
    ),
    ContractFieldTypeKind.bool => const SampleExpressionPair(
      baseline: literalTrue,
      mutated: literalFalse,
    ),
    ContractFieldTypeKind.dateTime => SampleExpressionPair(
      baseline: refer('DateTime').newInstanceNamed('utc', <Expression>[
        literalNum(2026),
        literalNum(1),
        literalNum(salt % 27 + 1),
      ]),
      mutated: refer('DateTime').newInstanceNamed('utc', <Expression>[
        literalNum(2026),
        literalNum(6),
        literalNum(salt % 27 + 2),
      ]),
    ),
    ContractFieldTypeKind.duration => SampleExpressionPair(
      baseline: refer('Duration').newInstanceNamed('', <Expression>[
        literalNum(15 + salt),
      ], <String, Expression>{}),
      mutated: refer('Duration').newInstanceNamed('', <Expression>[
        literalNum(90 + salt),
      ], <String, Expression>{}),
    ),
    ContractFieldTypeKind.uri => SampleExpressionPair(
      baseline: refer('Uri')
          .property('parse')
          .call(<Expression>[literalString('https://example.test/a/$salt')]),
      mutated: refer('Uri').property('parse').call(<Expression>[
        literalString('https://example.test/b/${salt + 1}'),
      ]),
    ),
    ContractFieldTypeKind.bigInt => SampleExpressionPair(
      baseline: refer('BigInt')
          .property('from')
          .call(<Expression>[literalNum(1000 + salt)]),
      mutated: refer('BigInt')
          .property('from')
          .call(<Expression>[literalNum(9000 + salt)]),
    ),
    ContractFieldTypeKind.enumType => _enumPair(field),
    ContractFieldTypeKind.list => _collectionPair(field, salt, activeTypes),
    ContractFieldTypeKind.set => _collectionPair(field, salt, activeTypes),
    ContractFieldTypeKind.map => _mapPair(field, salt, activeTypes),
    ContractFieldTypeKind.nestedZorphy => _nestedPair(field, salt, activeTypes),
    ContractFieldTypeKind.object => SampleExpressionPair(
      baseline: literalString('${field.name}-alpha-$salt'),
      mutated: literalString('${field.name}-beta-${salt + 1}'),
    ),
  };

  /// Whether a value of [field]'s type can be synthesized at all.
  ///
  /// A plain class the generator does not own (`FieldViolation`, a domain
  /// class) has no known constructor, so a synthesized literal would not
  /// compile. Variants holding one in a required position cannot be
  /// instantiated by the suite, and the emitter must degrade to the rows that
  /// need no sample instead of emitting code that does not build.
  bool canSynthesize(ZorphyContractFieldSpec field) => switch (field.typeKind) {
    ContractFieldTypeKind.object => _isObjectLike(field.dartTypeSource),
    ContractFieldTypeKind.list || ContractFieldTypeKind.set =>
      field.elementType == null || canSynthesize(field.elementType!),
    ContractFieldTypeKind.map =>
      (field.keyType == null || canSynthesize(field.keyType!)) &&
          (field.elementType == null || canSynthesize(field.elementType!)),
    ContractFieldTypeKind.nestedZorphy =>
      field.nestedVariant != null &&
          field.nestedVariant!.fields
              .where((f) => !f.isNullable)
              .every(canSynthesize),
    _ => true,
  };

  /// Whether every required field of [variant] can be synthesized.
  bool canInstantiate(ZorphyContractVariantSpec variant) =>
      variant.fields.where((f) => !f.isNullable).every(canSynthesize);

  static bool _isObjectLike(String source) {
    final type = source.endsWith('?')
        ? source.substring(0, source.length - 1)
        : source;
    return type == 'Object' || type == 'dynamic';
  }

  /// `ConcreteClass.fromTrusted(field: <expr>, ...)` — the emitted constructor.
  Expression buildFromTrusted(
    ZorphyContractVariantSpec variant, {
    required bool useMutated,
    int salt = 0,
    Set<String> activeTypes = const <String>{},
  }) {
    final named = <String, Expression>{};
    for (var i = 0; i < variant.fields.length; i++) {
      final field = variant.fields[i];
      if (field.isNullable) continue; // let the generator default the optional
      final pair = buildPair(field, salt: salt + i, activeTypes: activeTypes);
      named[field.name] = useMutated ? pair.mutated : pair.baseline;
    }
    return refer(variant.concreteClassName)
        .newInstanceNamed('fromTrusted', const <Expression>[], named);
  }

  /// A nullable field's non-null sample, used for `copyWith(field: null)` rows.
  Expression nullableSample(ZorphyContractFieldSpec field, {int salt = 0}) {
    final nonNullable = ZorphyContractFieldSpec(
      name: field.name,
      wireKey: field.wireKey,
      pointerPath: field.pointerPath,
      dartTypeSource: field.dartTypeSource.endsWith('?')
          ? field.dartTypeSource.substring(0, field.dartTypeSource.length - 1)
          : field.dartTypeSource,
      typeKind: field.typeKind,
      enumValues: field.enumValues,
      elementType: field.elementType,
      keyType: field.keyType,
      nestedVariant: field.nestedVariant,
    );
    return buildPair(nonNullable, salt: salt).baseline;
  }

  SampleExpressionPair _enumPair(ZorphyContractFieldSpec field) {
    final type = _referType(field.dartTypeSource);
    final values = field.enumValues;
    final first = type.property(values.isNotEmpty ? values.first : 'values');
    final second = type.property(
      values.length > 1
          ? values[1]
          : (values.isNotEmpty ? values.first : 'values'),
    );
    return SampleExpressionPair(baseline: first, mutated: second);
  }

  SampleExpressionPair _collectionPair(
    ZorphyContractFieldSpec field,
    int salt,
    Set<String> activeTypes,
  ) {
    final element =
        field.elementType ??
        const ZorphyContractFieldSpec(
          name: 'item',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        );
    final elementRef = _referType(element.dartTypeSource);
    final pair = buildPair(element, salt: salt + 1, activeTypes: activeTypes);
    return switch (field.typeKind) {
      ContractFieldTypeKind.set => SampleExpressionPair(
        baseline: literalSet(<Expression>{pair.baseline}, elementRef),
        mutated: literalSet(<Expression>{pair.mutated}, elementRef),
      ),
      _ => SampleExpressionPair(
        baseline: literalList(<Expression>[pair.baseline], elementRef),
        mutated: literalList(<Expression>[
          pair.baseline,
          pair.mutated,
        ], elementRef),
      ),
    };
  }

  SampleExpressionPair _mapPair(
    ZorphyContractFieldSpec field,
    int salt,
    Set<String> activeTypes,
  ) {
    final key =
        field.keyType ??
        const ZorphyContractFieldSpec(
          name: 'key',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        );
    final value =
        field.elementType ??
        const ZorphyContractFieldSpec(
          name: 'value',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        );
    final keyPair = buildPair(key, salt: salt + 1, activeTypes: activeTypes);
    final valuePair = buildPair(
      value,
      salt: salt + 2,
      activeTypes: activeTypes,
    );
    return SampleExpressionPair(
      baseline: literalMap(
        <Expression, Expression>{keyPair.baseline: valuePair.baseline},
        _referType(key.dartTypeSource),
        _referType(value.dartTypeSource),
      ),
      mutated: literalMap(
        <Expression, Expression>{keyPair.baseline: valuePair.mutated},
        _referType(key.dartTypeSource),
        _referType(value.dartTypeSource),
      ),
    );
  }

  SampleExpressionPair _nestedPair(
    ZorphyContractFieldSpec field,
    int salt,
    Set<String> activeTypes,
  ) {
    final nested = field.nestedVariant;
    if (nested == null || activeTypes.contains(nested.concreteClassName)) {
      // A self-referential record cannot be sampled finitely; the field is
      // nullable in that shape, so `null` is the honest baseline.
      return const SampleExpressionPair(
        baseline: literalNull,
        mutated: literalNull,
      );
    }
    final next = <String>{...activeTypes, nested.concreteClassName};
    return SampleExpressionPair(
      baseline: buildFromTrusted(
        nested,
        useMutated: false,
        salt: salt + 1,
        activeTypes: next,
      ),
      mutated: buildFromTrusted(
        nested,
        useMutated: true,
        salt: salt + 3,
        activeTypes: next,
      ),
    );
  }

  static Reference _referType(String source) {
    final trimmed = source.trim();
    final nullable = trimmed.endsWith('?');
    final symbol = nullable
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    return TypeReference(
      (b) => b
        ..symbol = symbol
        ..isNullable = nullable,
    );
  }
}
