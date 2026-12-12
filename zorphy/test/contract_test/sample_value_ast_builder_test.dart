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
}
