// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_spec_stage.dart:
// the class assembly order. The spec's named constructors are mirrored LAST,
// after every field, method and constructor, so their collision check sees the
// finished class (issue #1169).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  bool isConcreteLeaf = true,
  List<ZorphyNamedConstructorIr> namedConstructors = const [],
  List<ZorphyUserParamIr>? constConstructorParams,
  List<ZorphyUserMemberIr> computedGetters = const [],
}) => ZorphyNodeIr(
  className: r'$Route',
  cleanName: 'Route',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: isConcreteLeaf,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'route',
  fields: const [],
  namedConstructors: namedConstructors,
  constConstructorParams: constConstructorParams,
  computedGetters: computedGetters,
);

ZorphyNamedConstructorIr _named(
  String name, {
  String? documentation,
  bool fieldFormal = true,
}) => ZorphyNamedConstructorIr(
  name: name,
  isFactory: false,
  isConst: true,
  parameters: [
    ZorphyUserParamIr(
      name: 'path',
      type: 'String',
      isNamed: true,
      isRequired: true,
      isOptionalPositional: false,
      defaultValue: null,
      isFieldFormal: fieldFormal,
    ),
  ],
  initializers: const [],
  redirectTarget: null,
  documentation: documentation == null ? const [] : [documentation],
);

const _fields = [PolymorphicField(name: 'path', type: 'String')];

const _constParam = ZorphyUserParamIr(
  name: 'path',
  type: 'String',
  isNamed: true,
  isRequired: true,
  isOptionalPositional: false,
  defaultValue: null,
);

String _emit(ZorphyNodeIr node) =>
    const PolymorphicClassEmitter().emitNode(node: node, fields: _fields);

void main() {
  group('class assembly', () {
    test('a concrete value leaf carries the spec const, fromTrusted and the '
        'named mirror', () {
      final code = _emit(
        _node(
          namedConstructors: [_named('named')],
          constConstructorParams: const [_constParam],
        ),
      );

      expect(
        code,
        contains(
          'final class Route implements ZorphyValueBase, '
          'ZorphyBoundedWireEncodable',
        ),
      );
      expect(code, contains('final String path;'));
      expect(code, contains('const Route({required this.path});'));
      expect(code, contains('const Route.fromTrusted({required this.path});'));
      expect(code, contains('const Route.named({required this.path});'));
    });

    test('the named mirror is assembled after the other constructors', () {
      final code = _emit(
        _node(
          namedConstructors: [_named('named')],
          constConstructorParams: const [_constParam],
        ),
      );

      expect(
        code.indexOf('Route.named('),
        greaterThan(code.indexOf('Route.fromTrusted(')),
        reason: 'the mirror runs last so it can see every member',
      );
    });

    test(
      'a named constructor colliding with a generated member is skipped',
      () {
        final code = _emit(
          _node(
            namedConstructors: [
              _named('copyWith', documentation: '/// Mirrored copyWith.'),
            ],
            constConstructorParams: const [_constParam],
          ),
        );

        expect(code, isNot(contains('Route.copyWith(')));
        expect(code, isNot(contains('/// Mirrored copyWith.')));
      },
    );

    test('a sealed root does not mirror named constructors', () {
      final code = _emit(
        _node(isConcreteLeaf: false, namedConstructors: [_named('named')]),
      );

      expect(code, contains('sealed class Route'));
      expect(code, isNot(contains('Route.named(')));
    });

    test('computed getter bodies lower archetype references and keep unrelated '
        r'$ bindings intact', () {
      final code = _emit(
        _node(
          computedGetters: [
            ZorphyUserMemberIr(
              name: 'clone',
              isFactory: false,
              returnType: 'Route',
              typeParameters: const [],
              parameters: const [],
              bodySource: r'$Route.parse()',
              bodyIsLambda: true,
            ),
            ZorphyUserMemberIr(
              name: 'label',
              isFactory: false,
              returnType: 'String',
              typeParameters: const [],
              parameters: const [],
              bodySource: r"final $value = 1; return 'v=${$value}';",
              bodyIsLambda: false,
            ),
          ],
        ),
      );

      expect(code, contains('Route.parse()'));
      expect(code, isNot(contains(r'$Route')));
      expect(code, contains(r'final $value = 1;'));
      expect(code, contains(r"'v=${$value}'"));
    });

    test('a root with a cross-library subtype is emitted base, not sealed', () {
      // #1391 review: the cross-library base/sealed path. A root whose subtype
      // lives in another library must emit `base` (extendable across the
      // boundary) and never `sealed`; the sealed-root assertion above covers
      // the same-library case.
      final foreignLeaf = ZorphyNodeIr(
        className: r'$Circle',
        cleanName: 'Circle',
        archetype: ArchetypeKind.value,
        isSealedRoot: false,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: 'circle',
        fields: const [],
        qualifiedName: 'package:fixture/child.dart#Circle',
      );
      final root = ZorphyNodeIr(
        className: r'$Route',
        cleanName: 'Route',
        archetype: ArchetypeKind.value,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: false,
        superTypes: const [],
        directSubTypes: [foreignLeaf],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: 'route',
        fields: const [],
        namedConstructors: const [],
        constConstructorParams: const [],
        qualifiedName: 'package:fixture/base.dart#Route',
      );
      final code = _emit(root);
      expect(code, contains('base class Route'));
      expect(code, isNot(contains('sealed class Route')));
    });
  });
}
