// Paired test for
// zorphy/lib/src/parser/polymorphic_ir/variant_factory_ir.dart: the IR record
// for a redirecting variant factory. The qualified target identity
// (`libraryUri#ClassName`) is the field that lets the emitter distinguish
// same-named variants across libraries (arrrrny/zorphy#1447).

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

void main() {
  group('ZorphyVariantFactoryIr', () {
    test('qualified target defaults to empty for a hand-built IR', () {
      const factory = ZorphyVariantFactoryIr(
        name: 'network',
        variantClassName: r'$NetworkFailure',
      );

      expect(factory.name, 'network');
      expect(factory.variantClassName, r'$NetworkFailure');
      expect(factory.variantQualifiedName, '');
      expect(factory.parameters, isEmpty);
      expect(factory.hasDeclaredParameters, isFalse);
      expect(factory.toString(), r'network = $NetworkFailure');
    });

    test('carries the qualified target identity beside the class name', () {
      const factory = ZorphyVariantFactoryIr(
        name: 'network',
        variantClassName: r'$NetworkFailure',
        variantQualifiedName: 'package:app/alpha.dart#\$NetworkFailure',
        hasDeclaredParameters: true,
      );

      expect(
        factory.variantQualifiedName,
        'package:app/alpha.dart#\$NetworkFailure',
      );
      expect(factory.hasDeclaredParameters, isTrue);
      expect(factory.toString(), r'network = $NetworkFailure');
    });

    test('declared parameters are carried verbatim', () {
      const param = ZorphyUserParamIr(
        name: 'isRetryable',
        type: 'bool',
        isNamed: true,
        isRequired: false,
        isOptionalPositional: false,
        defaultValue: 'false',
      );
      const factory = ZorphyVariantFactoryIr(
        name: 'network',
        variantClassName: r'$NetworkFailure',
        parameters: [param],
        hasDeclaredParameters: true,
      );

      expect(factory.parameters.single.name, 'isRetryable');
      expect(factory.parameters.single.defaultValue, 'false');
    });
  });
}
