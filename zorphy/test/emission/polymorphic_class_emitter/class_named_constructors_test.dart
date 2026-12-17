// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_named_constructors.dart:
// redirect mirroring and the constructor-signature compatibility it decides on.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _value(String className, List<ZorphyNamedConstructorIr> ctors) =>
    ZorphyNodeIr(
      className: className,
      cleanName: concreteTypeName(className),
      archetype: ArchetypeKind.value,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: concreteTypeName(className).toLowerCase(),
      principalKeyFields: const ['id'],
      namedConstructors: ctors,
    );

ZorphyUserParamIr _param(
  String name,
  String type, {
  bool named = true,
  bool required = true,
}) => ZorphyUserParamIr(
  name: name,
  type: type,
  isNamed: named,
  isRequired: required,
  isOptionalPositional: false,
  defaultValue: null,
);

ZorphyNamedConstructorIr _redirect(
  String name,
  List<ZorphyUserParamIr> parameters,
  String target, {
  bool isConst = false,
}) => ZorphyNamedConstructorIr(
  name: name,
  isFactory: true,
  isConst: isConst,
  parameters: parameters,
  initializers: const [],
  redirectTarget: target,
  documentation: const [],
);

String _emit(ZorphyNodeIr node, List<PolymorphicField> fields) =>
    const PolymorphicClassEmitter().emitNode(node: node, fields: fields);

void main() {
  test('a redirect whose signature the target accepts is emitted', () {
    final code = _emit(
      _value(r'$Config', [
        _redirect('alias', [_param('id', 'String')], r'$Config.fromTrusted'),
      ]),
      const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(
      code,
      contains(
        'factory Config.alias({required String id}) = Config.fromTrusted;',
      ),
    );
  });

  test('a const redirect to a non-const target is skipped', () {
    // A collection field makes `fromTrusted` snapshot and therefore non-const;
    // a const alias may not redirect to it.
    final code = _emit(
      _value(r'$Config', [
        _redirect(
          'alias',
          [_param('tags', 'List<String>')],
          r'$Config.fromTrusted',
          isConst: true,
        ),
      ]),
      const [PolymorphicField(name: 'tags', type: 'List<String>')],
    );

    expect(code, isNot(contains('Config.alias(')));
  });

  test(
    'a redirect forwarding a named argument the target lacks is skipped',
    () {
      final code = _emit(
        _value(r'$Config', [
          _redirect('alias', [
            _param('other', 'String'),
          ], r'$Config.fromTrusted'),
        ]),
        const [PolymorphicField(name: 'id', type: 'String')],
      );

      expect(code, isNot(contains('Config.alias(')));
    },
  );
}
