// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/variant_rewriter.dart:
// token-aware `$Variant` lowering and the archetype-scoped lowering used for
// computed getter bodies (#1506 review).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyUserMemberIr _getter(String name, String body, {bool lambda = true}) =>
    ZorphyUserMemberIr(
      name: name,
      isFactory: false,
      returnType: 'Object',
      typeParameters: const [],
      parameters: const [],
      bodySource: body,
      bodyIsLambda: lambda,
    );

ZorphyNodeIr _node(List<ZorphyUserMemberIr> computedGetters) => ZorphyNodeIr(
  className: r'$Circle',
  cleanName: 'Circle',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'circle',
  computedGetters: computedGetters,
);

String _emit(List<ZorphyUserMemberIr> computedGetters) =>
    const PolymorphicClassEmitter().emitNode(
      node: _node(computedGetters),
      fields: const [PolymorphicField(name: 'n', type: 'int')],
    );

void main() {
  test('a computed getter lowers archetype references', () {
    final code = _emit([_getter('copy', r'$Circle(2)')]);

    expect(code, contains('Circle(2)'));
    expect(code, isNot(contains(r'$Circle')));
  });

  test('a computed getter keeps local \$ bindings and their interpolation', () {
    final code = _emit([
      _getter(
        'label',
        r"final $value = 1; return 'v=${$value}';",
        lambda: false,
      ),
    ]);

    expect(code, contains(r'final $value = 1;'));
    expect(code, contains(r"'v=${$value}'"));
  });

  test('string literals and comments keep their \$ text', () {
    final code = _emit([_getter('prose', r"'$Circle' // $Circle")]);

    expect(code, contains(r"'$Circle'"));
    expect(code, contains(r'// $Circle'));
  });

  test(
    'portableConstructorDefault leaves string-literal dollars untouched',
    () {
      final lowered = PolymorphicClassEmitter.portableConstructorDefault(
        r"'$raw'",
        selfLowered: 'Circle',
        staticMemberNames: const {},
      );

      expect(lowered, r"'$raw'");
    },
  );
}
