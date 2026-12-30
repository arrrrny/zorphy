import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/sample_value_ast_builder.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

/// The contract emitter renders with null-safety syntax, where a nullable
/// `TypeReference` turns `.property(...)` into a null-aware `?.` access.
String _source(Expression expression) => expression
    .accept(
      DartEmitter.scoped(orderDirectives: true, useNullSafetySyntax: true),
    )
    .toString();

/// The contract suite's samples are AST, so the only way to see the bug a
/// consumer sees is to render them: a nullable enum field must sample a
/// non-null member, never a null-aware access on the type literal
/// (`NetworkFailureReason?.tls`), which the analyzer rejects as
/// `invalid_null_aware_operator` (zorphy#1023).
void main() {
  const builder = SampleValueAstBuilder();
  const nullableEnum = ZorphyContractFieldSpec(
    name: 'reason',
    dartTypeSource: 'NetworkFailureReason?',
    typeKind: ContractFieldTypeKind.enumType,
    isNullable: true,
    enumValues: <String>['tls', 'dns'],
  );
  const nonNullableEnum = ZorphyContractFieldSpec(
    name: 'reason',
    dartTypeSource: 'NetworkFailureReason',
    typeKind: ContractFieldTypeKind.enumType,
    enumValues: <String>['tls', 'dns'],
  );
  const nullableEnumList = ZorphyContractFieldSpec(
    name: 'reasons',
    dartTypeSource: 'List<NetworkFailureReason?>',
    typeKind: ContractFieldTypeKind.list,
    elementType: nullableEnum,
  );

  group('SampleValueAstBuilder', () {
    test(
      'a nullable enum samples plain members, never a null-aware access',
      () {
        final pair = builder.buildPair(nullableEnum);

        expect(_source(pair.baseline), equals('NetworkFailureReason.tls'));
        expect(_source(pair.mutated), equals('NetworkFailureReason.dns'));
        expect(_source(pair.baseline), isNot(contains('?.')));
        expect(_source(pair.mutated), isNot(contains('?.')));
      },
    );

    test('the nullable copyWith sample is the non-null member', () {
      expect(
        _source(builder.nullableSample(nullableEnum)),
        equals('NetworkFailureReason.tls'),
      );
    });

    test('a non-nullable enum samples its members unchanged', () {
      final pair = builder.buildPair(nonNullableEnum);

      expect(_source(pair.baseline), equals('NetworkFailureReason.tls'));
      expect(_source(pair.mutated), equals('NetworkFailureReason.dns'));
    });

    test('a nullable enum collection element samples a plain member', () {
      final pair = builder.buildPair(nullableEnumList);

      expect(
        _source(pair.baseline),
        equals('<NetworkFailureReason?>[NetworkFailureReason.tls]'),
      );
      expect(_source(pair.mutated), contains('NetworkFailureReason.dns'));
      expect(_source(pair.baseline), isNot(contains('?.')));
      expect(_source(pair.mutated), isNot(contains('?.')));
    });
  });

  group('SampleValueAstBuilder scalar pairs', () {
    ZorphyContractFieldSpec spec(
      ContractFieldTypeKind kind, {
      String name = 'value',
      String? dartTypeSource,
      bool isNullable = false,
      List<String> enumValues = const <String>[],
      ZorphyContractFieldSpec? elementType,
      ZorphyContractFieldSpec? keyType,
      ZorphyContractVariantSpec? nestedVariant,
    }) => ZorphyContractFieldSpec(
      name: name,
      dartTypeSource: dartTypeSource ?? 'String',
      typeKind: kind,
      isNullable: isNullable,
      enumValues: enumValues,
      elementType: elementType,
      keyType: keyType,
      nestedVariant: nestedVariant,
    );

    String baseline(
      ZorphyContractFieldSpec field, {
      int salt = 0,
      Set<String> activeTypes = const <String>{},
    }) => _source(
      builder.buildPair(field, salt: salt, activeTypes: activeTypes).baseline,
    );

    String mutated(
      ZorphyContractFieldSpec field, {
      int salt = 0,
      Set<String> activeTypes = const <String>{},
    }) => _source(
      builder.buildPair(field, salt: salt, activeTypes: activeTypes).mutated,
    );

    test('string carries the field name and the salt', () {
      final field = spec(ContractFieldTypeKind.string);
      expect(baseline(field), "'value-alpha-0'");
      expect(mutated(field), "'value-beta-1'");
      expect(baseline(field, salt: 4), "'value-alpha-4'");
      expect(mutated(field, salt: 4), "'value-beta-5'");
    });

    test(r'a string field whose Dart name contains $ emits a clean sample, not a bare interpolation (zorphy#1518)', () {
      // Regression: the sample went through raw-less literalString, so a field
      // name with $ was emitted as a live interpolation and the generated
      // test did not compile. The fix emits a raw/escaped literal.
      final field = ZorphyContractFieldSpec(
        name: r'price$cents',
        dartTypeSource: 'String',
        typeKind: ContractFieldTypeKind.string,
      );
      final pair = builder.buildPair(field);
      expect(
        _source(pair.baseline),
        anyOf(
          contains(r"r'price$cents-alpha-0'"),
          contains(r"'price\$cents-alpha-0'"),
        ),
        reason: r'the alpha sample must be a clean literal, not a bare $ interpolation',
      );
      expect(
        _source(pair.mutated),
        anyOf(
          contains(r"r'price$cents-beta-1'"),
          contains(r"'price\$cents-beta-1'"),
        ),
        reason: r'the beta sample must be a clean literal, not a bare $ interpolation',
      );
    });

    test('object is a string-shaped sample', () {
      final field = spec(ContractFieldTypeKind.object);
      expect(baseline(field), "'value-alpha-0'");
      expect(mutated(field), "'value-beta-1'");
    });

    test('int, double and num offset by the salt', () {
      expect(baseline(spec(ContractFieldTypeKind.int)), '100');
      expect(mutated(spec(ContractFieldTypeKind.int)), '200');
      expect(baseline(spec(ContractFieldTypeKind.int), salt: 5), '105');
      expect(mutated(spec(ContractFieldTypeKind.int), salt: 5), '205');

      expect(baseline(spec(ContractFieldTypeKind.double)), '1.5');
      expect(mutated(spec(ContractFieldTypeKind.double)), '9.75');
      expect(baseline(spec(ContractFieldTypeKind.double), salt: 1), '2.5');
      expect(mutated(spec(ContractFieldTypeKind.double), salt: 1), '10.75');

      expect(baseline(spec(ContractFieldTypeKind.num)), '42');
      expect(mutated(spec(ContractFieldTypeKind.num)), '84.5');
      expect(baseline(spec(ContractFieldTypeKind.num), salt: 2), '44');
      expect(mutated(spec(ContractFieldTypeKind.num), salt: 2), '86.5');
    });

    test('bool samples true against false', () {
      final pair = builder.buildPair(spec(ContractFieldTypeKind.bool));
      expect(_source(pair.baseline), 'true');
      expect(_source(pair.mutated), 'false');
    });

    test('dateTime offsets the day and pins the month', () {
      final field = spec(ContractFieldTypeKind.dateTime);
      expect(baseline(field), 'DateTime.utc(2026, 1, 1, )');
      expect(mutated(field), 'DateTime.utc(2026, 6, 2, )');
      expect(baseline(field, salt: 28), 'DateTime.utc(2026, 1, 29, )');
      expect(mutated(field, salt: 28), 'DateTime.utc(2026, 6, 30, )');
    });

    test('duration uses the named seconds constructor', () {
      final field = spec(ContractFieldTypeKind.duration);
      expect(baseline(field), 'Duration(seconds: 15)');
      expect(mutated(field), 'Duration(seconds: 90)');
      expect(baseline(field, salt: 5), 'Duration(seconds: 20)');
      expect(mutated(field, salt: 5), 'Duration(seconds: 95)');
    });

    test('uri parses distinct paths', () {
      final field = spec(ContractFieldTypeKind.uri);
      expect(baseline(field), "Uri.parse('https://example.test/a/0')");
      expect(mutated(field), "Uri.parse('https://example.test/b/1')");
      expect(baseline(field, salt: 3), "Uri.parse('https://example.test/a/3')");
      expect(mutated(field, salt: 3), "Uri.parse('https://example.test/b/4')");
    });

    test('bigInt samples two distinct magnitudes', () {
      final field = spec(ContractFieldTypeKind.bigInt);
      expect(baseline(field), 'BigInt.from(1000)');
      expect(mutated(field), 'BigInt.from(9000)');
      expect(baseline(field, salt: 10), 'BigInt.from(1010)');
      expect(mutated(field, salt: 10), 'BigInt.from(9010)');
    });

    test('enum falls back to values and reuses a single member', () {
      final empty = spec(ContractFieldTypeKind.enumType);
      expect(baseline(empty), 'String.values');
      expect(mutated(empty), 'String.values');

      final single = spec(
        ContractFieldTypeKind.enumType,
        enumValues: const <String>['tls'],
      );
      expect(baseline(single), 'String.tls');
      expect(mutated(single), 'String.tls');

      final two = spec(
        ContractFieldTypeKind.enumType,
        enumValues: const <String>['tls', 'dns'],
      );
      expect(baseline(two), 'String.tls');
      expect(mutated(two), 'String.dns');
    });

    test('enum strips the nullable marker and trims the type source', () {
      final field = spec(
        ContractFieldTypeKind.enumType,
        dartTypeSource: '  Reason?  ',
        isNullable: true,
        enumValues: const <String>['tls', 'dns'],
      );
      expect(baseline(field), 'Reason.tls');
      expect(mutated(field), 'Reason.dns');
    });

    test('list renders a typed literal and grows the mutation', () {
      final field = spec(
        ContractFieldTypeKind.list,
        elementType: spec(
          ContractFieldTypeKind.int,
          name: 'item',
          dartTypeSource: 'int',
        ),
      );
      expect(baseline(field), '<int>[101]');
      expect(mutated(field), '<int>[101, 201, ]');
    });

    test('list defaults a missing element to String', () {
      final field = spec(ContractFieldTypeKind.list);
      expect(baseline(field), "<String>['item-alpha-1']");
      expect(mutated(field), "<String>['item-alpha-1', 'item-beta-2', ]");
    });

    test('set renders a typed literal and swaps the element', () {
      final field = spec(
        ContractFieldTypeKind.set,
        elementType: spec(
          ContractFieldTypeKind.int,
          name: 'item',
          dartTypeSource: 'int',
        ),
      );
      expect(baseline(field), '<int>{101}');
      expect(mutated(field), '<int>{201}');
    });

    test('map keeps the key and mutates the value', () {
      final field = spec(
        ContractFieldTypeKind.map,
        keyType: spec(ContractFieldTypeKind.string, name: 'key'),
        elementType: spec(
          ContractFieldTypeKind.int,
          name: 'item',
          dartTypeSource: 'int',
        ),
      );
      expect(baseline(field), "<String, int>{'key-alpha-1': 102}");
      expect(mutated(field), "<String, int>{'key-alpha-1': 202}");
    });

    test('map defaults missing key and value to String', () {
      final field = spec(ContractFieldTypeKind.map);
      expect(
        baseline(field),
        "<String, String>{'key-alpha-1': 'value-alpha-2'}",
      );
      expect(mutated(field), "<String, String>{'key-alpha-1': 'value-beta-3'}");
    });

    test('a nullable element type reaches the literal type argument', () {
      final field = spec(
        ContractFieldTypeKind.list,
        elementType: spec(
          ContractFieldTypeKind.string,
          name: 'item',
          dartTypeSource: 'Item?',
        ),
      );
      expect(baseline(field), "<Item?>['item-alpha-1']");
    });
  });

  group('SampleValueAstBuilder nested and cyclic samples', () {
    final node = ZorphyContractVariantSpec(
      concreteClassName: 'Node',
      fields: const <ZorphyContractFieldSpec>[],
      pointerPaths: const <String>[],
    );
    final inner = ZorphyContractVariantSpec(
      concreteClassName: 'Inner',
      fields: const <ZorphyContractFieldSpec>[
        ZorphyContractFieldSpec(
          name: 'name',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
      ],
      pointerPaths: const <String>[],
    );
    final nestedNode = ZorphyContractFieldSpec(
      name: 'child',
      dartTypeSource: 'Node',
      typeKind: ContractFieldTypeKind.nestedZorphy,
      nestedVariant: node,
    );

    test('an unexpanded cyclic element samples the empty collection', () {
      const activeTypes = <String>{'Node'};
      final list = builder.buildPair(
        ZorphyContractFieldSpec(
          name: 'children',
          dartTypeSource: 'List<Node>',
          typeKind: ContractFieldTypeKind.list,
          elementType: nestedNode,
        ),
        activeTypes: activeTypes,
      );
      expect(_source(list.baseline), '<Node>[]');
      expect(_source(list.mutated), '<Node>[]');

      final set = builder.buildPair(
        ZorphyContractFieldSpec(
          name: 'children',
          dartTypeSource: 'Set<Node>',
          typeKind: ContractFieldTypeKind.set,
          elementType: nestedNode,
        ),
        activeTypes: activeTypes,
      );
      expect(_source(set.baseline), '<Node>{}');

      final map = builder.buildPair(
        ZorphyContractFieldSpec(
          name: 'byName',
          dartTypeSource: 'Map<String, Node>',
          typeKind: ContractFieldTypeKind.map,
          keyType: const ZorphyContractFieldSpec(
            name: 'key',
            dartTypeSource: 'String',
            typeKind: ContractFieldTypeKind.string,
          ),
          elementType: nestedNode,
        ),
        activeTypes: activeTypes,
      );
      expect(_source(map.baseline), '<String, Node>{}');
      expect(_source(map.mutated), '<String, Node>{}');
    });

    test('a nested variant samples fromTrusted on both sides', () {
      final pair = builder.buildPair(
        ZorphyContractFieldSpec(
          name: 'inner',
          dartTypeSource: 'Inner',
          typeKind: ContractFieldTypeKind.nestedZorphy,
          nestedVariant: inner,
        ),
      );
      expect(_source(pair.baseline), "Inner.fromTrusted(name: 'name-alpha-1')");
      expect(_source(pair.mutated), "Inner.fromTrusted(name: 'name-beta-4')");
    });

    test('a self-referential record samples null', () {
      final pair = builder.buildPair(nestedNode, activeTypes: const {'Node'});
      expect(_source(pair.baseline), 'null');
      expect(_source(pair.mutated), 'null');
    });

    test('a field without a nested variant samples null', () {
      final pair = builder.buildPair(
        const ZorphyContractFieldSpec(
          name: 'child',
          dartTypeSource: 'Node',
          typeKind: ContractFieldTypeKind.nestedZorphy,
        ),
      );
      expect(_source(pair.baseline), 'null');
      expect(_source(pair.mutated), 'null');
    });
  });

  group('SampleValueAstBuilder synthesis predicates', () {
    const objectField = ZorphyContractFieldSpec(
      name: 'violation',
      dartTypeSource: 'FieldViolation',
      typeKind: ContractFieldTypeKind.object,
    );
    const unsynthesizable = ZorphyContractFieldSpec(
      name: 'node',
      dartTypeSource: 'Node',
      typeKind: ContractFieldTypeKind.nestedZorphy,
      nestedVariant: ZorphyContractVariantSpec(
        concreteClassName: 'Node',
        fields: <ZorphyContractFieldSpec>[],
        pointerPaths: <String>[],
      ),
    );

    test('object-like sources are synthesizable, other classes are not', () {
      expect(
        builder.canSynthesize(
          const ZorphyContractFieldSpec(
            name: 'o',
            dartTypeSource: 'Object',
            typeKind: ContractFieldTypeKind.object,
          ),
        ),
        isTrue,
      );
      expect(
        builder.canSynthesize(
          const ZorphyContractFieldSpec(
            name: 'o',
            dartTypeSource: 'dynamic',
            typeKind: ContractFieldTypeKind.object,
          ),
        ),
        isTrue,
      );
      expect(
        builder.canSynthesize(
          const ZorphyContractFieldSpec(
            name: 'o',
            dartTypeSource: ' Object? ',
            typeKind: ContractFieldTypeKind.object,
          ),
        ),
        isTrue,
      );
      expect(builder.canSynthesize(objectField), isFalse);
    });

    test('a collection is blocked only by an unsynthesizable element', () {
      const list = ZorphyContractFieldSpec(
        name: 'items',
        dartTypeSource: 'List<String>',
        typeKind: ContractFieldTypeKind.list,
      );
      expect(builder.canSynthesize(list), isTrue);

      const listOfObject = ZorphyContractFieldSpec(
        name: 'items',
        dartTypeSource: 'List<FieldViolation>',
        typeKind: ContractFieldTypeKind.list,
        elementType: objectField,
      );
      expect(builder.canSynthesize(listOfObject), isFalse);

      const cyclicList = ZorphyContractFieldSpec(
        name: 'nodes',
        dartTypeSource: 'List<Node>',
        typeKind: ContractFieldTypeKind.list,
        elementType: unsynthesizable,
      );
      expect(
        builder.canSynthesize(cyclicList, activeTypes: const {'Node'}),
        isTrue,
      );

      // A cyclic element whose own required field cannot be synthesized is
      // still samplable as an empty collection only while the cycle is
      // active: the unexpanded branch must win over the element's synthesis.
      const cyclicWithBadField = ZorphyContractFieldSpec(
        name: 'node',
        dartTypeSource: 'Node',
        typeKind: ContractFieldTypeKind.nestedZorphy,
        nestedVariant: ZorphyContractVariantSpec(
          concreteClassName: 'Node',
          fields: <ZorphyContractFieldSpec>[objectField],
          pointerPaths: <String>[],
        ),
      );
      const cyclicBadList = ZorphyContractFieldSpec(
        name: 'nodes',
        dartTypeSource: 'List<Node>',
        typeKind: ContractFieldTypeKind.list,
        elementType: cyclicWithBadField,
      );
      expect(
        builder.canSynthesize(cyclicBadList, activeTypes: const {'Node'}),
        isTrue,
      );
      expect(builder.canSynthesize(cyclicBadList), isFalse);

      expect(
        builder.canSynthesize(
          const ZorphyContractFieldSpec(
            name: 'items',
            dartTypeSource: 'Set<String>',
            typeKind: ContractFieldTypeKind.set,
          ),
        ),
        isTrue,
      );
    });

    test('a map needs both key and value synthesizable', () {
      const ok = ZorphyContractFieldSpec(
        name: 'm',
        dartTypeSource: 'Map<String, int>',
        typeKind: ContractFieldTypeKind.map,
      );
      expect(builder.canSynthesize(ok), isTrue);

      const badKey = ZorphyContractFieldSpec(
        name: 'm',
        dartTypeSource: 'Map<FieldViolation, String>',
        typeKind: ContractFieldTypeKind.map,
        keyType: objectField,
        elementType: ZorphyContractFieldSpec(
          name: 'value',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
      );
      expect(builder.canSynthesize(badKey), isFalse);

      const badValue = ZorphyContractFieldSpec(
        name: 'm',
        dartTypeSource: 'Map<String, FieldViolation>',
        typeKind: ContractFieldTypeKind.map,
        keyType: ZorphyContractFieldSpec(
          name: 'key',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
        elementType: objectField,
      );
      expect(builder.canSynthesize(badValue), isFalse);

      const typed = ZorphyContractFieldSpec(
        name: 'm',
        dartTypeSource: 'Map<String, int>',
        typeKind: ContractFieldTypeKind.map,
        keyType: ZorphyContractFieldSpec(
          name: 'key',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
        elementType: ZorphyContractFieldSpec(
          name: 'value',
          dartTypeSource: 'int',
          typeKind: ContractFieldTypeKind.int,
        ),
      );
      expect(builder.canSynthesize(typed), isTrue);

      const cyclicBadValue = ZorphyContractFieldSpec(
        name: 'm',
        dartTypeSource: 'Map<String, Node>',
        typeKind: ContractFieldTypeKind.map,
        keyType: ZorphyContractFieldSpec(
          name: 'key',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
        elementType: ZorphyContractFieldSpec(
          name: 'node',
          dartTypeSource: 'Node',
          typeKind: ContractFieldTypeKind.nestedZorphy,
          nestedVariant: ZorphyContractVariantSpec(
            concreteClassName: 'Node',
            fields: <ZorphyContractFieldSpec>[objectField],
            pointerPaths: <String>[],
          ),
        ),
      );
      expect(
        builder.canSynthesize(cyclicBadValue, activeTypes: const {'Node'}),
        isTrue,
      );

      const cyclicValue = ZorphyContractFieldSpec(
        name: 'm',
        dartTypeSource: 'Map<String, Node>',
        typeKind: ContractFieldTypeKind.map,
        keyType: ZorphyContractFieldSpec(
          name: 'key',
          dartTypeSource: 'String',
          typeKind: ContractFieldTypeKind.string,
        ),
        elementType: unsynthesizable,
      );
      expect(
        builder.canSynthesize(cyclicValue, activeTypes: const {'Node'}),
        isTrue,
      );
    });

    test('a nested variant needs every required field synthesizable', () {
      const noVariant = ZorphyContractFieldSpec(
        name: 'n',
        dartTypeSource: 'Node',
        typeKind: ContractFieldTypeKind.nestedZorphy,
      );
      expect(builder.canSynthesize(noVariant), isFalse);

      const requiredBad = ZorphyContractFieldSpec(
        name: 'n',
        dartTypeSource: 'Node',
        typeKind: ContractFieldTypeKind.nestedZorphy,
        nestedVariant: ZorphyContractVariantSpec(
          concreteClassName: 'Node',
          fields: <ZorphyContractFieldSpec>[objectField],
          pointerPaths: <String>[],
        ),
      );
      expect(builder.canSynthesize(requiredBad), isFalse);

      const nullableBad = ZorphyContractFieldSpec(
        name: 'n',
        dartTypeSource: 'Node',
        typeKind: ContractFieldTypeKind.nestedZorphy,
        nestedVariant: ZorphyContractVariantSpec(
          concreteClassName: 'Node',
          fields: <ZorphyContractFieldSpec>[
            ZorphyContractFieldSpec(
              name: 'violation',
              dartTypeSource: 'FieldViolation',
              typeKind: ContractFieldTypeKind.object,
              isNullable: true,
            ),
          ],
          pointerPaths: <String>[],
        ),
      );
      expect(builder.canSynthesize(nullableBad), isTrue);
    });

    test('canInstantiate only requires the non-nullable fields', () {
      const variant = ZorphyContractVariantSpec(
        concreteClassName: 'A',
        fields: <ZorphyContractFieldSpec>[
          ZorphyContractFieldSpec(
            name: 'name',
            dartTypeSource: 'String',
            typeKind: ContractFieldTypeKind.string,
          ),
          ZorphyContractFieldSpec(
            name: 'violation',
            dartTypeSource: 'FieldViolation',
            typeKind: ContractFieldTypeKind.object,
          ),
        ],
        pointerPaths: <String>[],
      );
      expect(builder.canInstantiate(variant), isFalse);

      const nullableOnly = ZorphyContractVariantSpec(
        concreteClassName: 'A',
        fields: <ZorphyContractFieldSpec>[
          ZorphyContractFieldSpec(
            name: 'violation',
            dartTypeSource: 'FieldViolation',
            typeKind: ContractFieldTypeKind.object,
            isNullable: true,
          ),
        ],
        pointerPaths: <String>[],
      );
      expect(builder.canInstantiate(nullableOnly), isTrue);
    });
  });

  group('SampleValueAstBuilder distinctness and construction', () {
    test('enum distinctness needs more than one member', () {
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 'e',
            dartTypeSource: 'E',
            typeKind: ContractFieldTypeKind.enumType,
            enumValues: <String>['a', 'b'],
          ),
        ),
        isTrue,
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 'e',
            dartTypeSource: 'E',
            typeKind: ContractFieldTypeKind.enumType,
            enumValues: <String>['a'],
          ),
        ),
        isFalse,
      );
    });

    test('list distinctness follows the element', () {
      const list = ZorphyContractFieldSpec(
        name: 'items',
        dartTypeSource: 'List<String>',
        typeKind: ContractFieldTypeKind.list,
      );
      expect(builder.hasDistinctMutatedValue(list), isTrue);

      const cyclic = ZorphyContractFieldSpec(
        name: 'nodes',
        dartTypeSource: 'List<Node>',
        typeKind: ContractFieldTypeKind.list,
        elementType: ZorphyContractFieldSpec(
          name: 'node',
          dartTypeSource: 'Node',
          typeKind: ContractFieldTypeKind.nestedZorphy,
          nestedVariant: ZorphyContractVariantSpec(
            concreteClassName: 'Node',
            fields: <ZorphyContractFieldSpec>[],
            pointerPaths: <String>[],
          ),
        ),
      );
      expect(
        builder.hasDistinctMutatedValue(cyclic, activeTypes: const {'Node'}),
        isFalse,
      );
    });

    test('set and map distinctness follow the element', () {
      const singleEnum = ZorphyContractFieldSpec(
        name: 'e',
        dartTypeSource: 'E',
        typeKind: ContractFieldTypeKind.enumType,
        enumValues: <String>['a'],
      );
      const twoEnum = ZorphyContractFieldSpec(
        name: 'e',
        dartTypeSource: 'E',
        typeKind: ContractFieldTypeKind.enumType,
        enumValues: <String>['a', 'b'],
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 's',
            dartTypeSource: 'Set<E>',
            typeKind: ContractFieldTypeKind.set,
            elementType: twoEnum,
          ),
        ),
        isTrue,
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 's',
            dartTypeSource: 'Set<E>',
            typeKind: ContractFieldTypeKind.set,
            elementType: singleEnum,
          ),
        ),
        isFalse,
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 'm',
            dartTypeSource: 'Map<String, E>',
            typeKind: ContractFieldTypeKind.map,
            elementType: twoEnum,
          ),
        ),
        isTrue,
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 'm',
            dartTypeSource: 'Map<String, E>',
            typeKind: ContractFieldTypeKind.map,
          ),
        ),
        isTrue,
      );
    });

    test('nested distinctness requires an active, distinct variant', () {
      const plain = ZorphyContractVariantSpec(
        concreteClassName: 'Inner',
        fields: <ZorphyContractFieldSpec>[
          ZorphyContractFieldSpec(
            name: 'name',
            dartTypeSource: 'String',
            typeKind: ContractFieldTypeKind.string,
          ),
        ],
        pointerPaths: <String>[],
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 'inner',
            dartTypeSource: 'Inner',
            typeKind: ContractFieldTypeKind.nestedZorphy,
            nestedVariant: plain,
          ),
        ),
        isTrue,
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 'inner',
            dartTypeSource: 'Inner',
            typeKind: ContractFieldTypeKind.nestedZorphy,
            nestedVariant: plain,
          ),
          activeTypes: const {'Inner'},
        ),
        isFalse,
      );

      const singleEnum = ZorphyContractVariantSpec(
        concreteClassName: 'Single',
        fields: <ZorphyContractFieldSpec>[
          ZorphyContractFieldSpec(
            name: 'mode',
            dartTypeSource: 'Mode',
            typeKind: ContractFieldTypeKind.enumType,
            enumValues: <String>['only'],
          ),
        ],
        pointerPaths: <String>[],
      );
      expect(
        builder.hasDistinctMutatedValue(
          const ZorphyContractFieldSpec(
            name: 'single',
            dartTypeSource: 'Single',
            typeKind: ContractFieldTypeKind.nestedZorphy,
            nestedVariant: singleEnum,
          ),
        ),
        isFalse,
      );

      const noVariant = ZorphyContractFieldSpec(
        name: 'none',
        dartTypeSource: 'None',
        typeKind: ContractFieldTypeKind.nestedZorphy,
      );
      expect(builder.hasDistinctMutatedValue(noVariant), isFalse);
    });

    test('buildFromTrusted names every non-nullable field with its salt', () {
      const variant = ZorphyContractVariantSpec(
        concreteClassName: 'Item',
        fields: <ZorphyContractFieldSpec>[
          ZorphyContractFieldSpec(
            name: 'a',
            dartTypeSource: 'String',
            typeKind: ContractFieldTypeKind.string,
          ),
          ZorphyContractFieldSpec(
            name: 'opt',
            dartTypeSource: 'String',
            typeKind: ContractFieldTypeKind.string,
            isNullable: true,
          ),
          ZorphyContractFieldSpec(
            name: 'b',
            dartTypeSource: 'int',
            typeKind: ContractFieldTypeKind.int,
          ),
        ],
        pointerPaths: <String>[],
      );

      expect(
        _source(builder.buildFromTrusted(variant, useMutated: false)),
        "Item.fromTrusted(a: 'a-alpha-0', b: 102, )",
      );
      expect(
        _source(builder.buildFromTrusted(variant, useMutated: true)),
        "Item.fromTrusted(a: 'a-beta-1', b: 202, )",
      );
    });

    test('nullableSample strips the marker and keeps the salt', () {
      expect(
        _source(
          builder.nullableSample(
            const ZorphyContractFieldSpec(
              name: 'reason',
              dartTypeSource: 'Reason?',
              typeKind: ContractFieldTypeKind.enumType,
              enumValues: <String>['tls', 'dns'],
            ),
          ),
        ),
        'Reason.tls',
      );
      expect(
        _source(
          builder.nullableSample(
            const ZorphyContractFieldSpec(
              name: 'count',
              dartTypeSource: 'int?',
              typeKind: ContractFieldTypeKind.int,
            ),
            salt: 3,
          ),
        ),
        '103',
      );
      expect(
        _source(
          builder.nullableSample(
            const ZorphyContractFieldSpec(
              name: 'count',
              dartTypeSource: 'int',
              typeKind: ContractFieldTypeKind.int,
            ),
          ),
        ),
        '100',
      );
    });

    test('uint8List fields synthesize unequal byte-list pairs', () {
      const field = ZorphyContractFieldSpec(
        name: 'bytes',
        dartTypeSource: 'Uint8List',
        typeKind: ContractFieldTypeKind.uint8List,
      );
      final pair = builder.buildPair(field);
      expect(_source(pair.baseline), contains('Uint8List.fromList'));
      expect(_source(pair.mutated), contains('Uint8List.fromList'));
      expect(_source(pair.baseline), isNot(_source(pair.mutated)));
    });
  });
}
