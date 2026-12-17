// Paired test for
// zorphy/lib/src/parser/polymorphic_ir/user_member_ir.dart: the parameter
// flags a mirrored constructor depends on, and the named-constructor record
// that carries a spec's declaration whole (issue #1169).

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

void main() {
  group('ZorphyUserParamIr', () {
    test('a plain parameter is neither a field formal nor a super formal', () {
      const param = ZorphyUserParamIr(
        name: 'seats',
        type: 'int',
        isNamed: true,
        isRequired: true,
        isOptionalPositional: false,
        defaultValue: '0',
      );

      expect(param.name, 'seats');
      expect(param.type, 'int');
      expect(param.isNamed, isTrue);
      expect(param.isRequired, isTrue);
      expect(param.defaultValue, '0');
      expect(param.isFieldFormal, isFalse);
      expect(param.isSuperFormal, isFalse);
    });

    test('a field formal carries its flag and its default is null', () {
      const param = ZorphyUserParamIr(
        name: 'id',
        type: null,
        isNamed: false,
        isRequired: false,
        isOptionalPositional: true,
        defaultValue: null,
        isFieldFormal: true,
      );

      expect(param.isFieldFormal, isTrue);
      expect(param.isOptionalPositional, isTrue);
      expect(param.type, isNull);
      expect(param.defaultValue, isNull);
    });
  });

  group('ZorphyNamedConstructorIr', () {
    test('carries parameters, initializers, redirect and documentation', () {
      const parameter = ZorphyUserParamIr(
        name: 'endpoint',
        type: 'Uri?',
        isNamed: true,
        isRequired: false,
        isOptionalPositional: false,
        defaultValue: null,
        isFieldFormal: true,
      );
      const constructor = ZorphyNamedConstructorIr(
        name: 'live',
        isFactory: true,
        isConst: true,
        parameters: [parameter],
        initializers: ['endpoint = null'],
        redirectTarget: r'$Config',
        documentation: ['/// A live config.'],
      );

      expect(constructor.name, 'live');
      expect(constructor.isFactory, isTrue);
      expect(constructor.isConst, isTrue);
      expect(constructor.parameters.single, same(parameter));
      expect(constructor.initializers, ['endpoint = null']);
      expect(constructor.redirectTarget, r'$Config');
      expect(constructor.documentation, ['/// A live config.']);
    });

    test('a generative constructor has no redirect target', () {
      const constructor = ZorphyNamedConstructorIr(
        name: 'mockFirst',
        isFactory: false,
        isConst: true,
        parameters: [],
        initializers: [],
        redirectTarget: null,
        documentation: [],
      );

      expect(constructor.redirectTarget, isNull);
      expect(constructor.isFactory, isFalse);
    });

    test('toString is the bare constructor name', () {
      const constructor = ZorphyNamedConstructorIr(
        name: 'mockFirst',
        isFactory: false,
        isConst: true,
        parameters: [],
        initializers: [],
        redirectTarget: null,
        documentation: [],
      );

      expect(constructor.toString(), 'mockFirst');
    });
  });
}
