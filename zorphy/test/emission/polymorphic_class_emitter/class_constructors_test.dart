// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_constructors.dart:
// the snapshotting `fromTrusted` seam and its const-ness rule.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf(
  String className, {
  List<ZorphyFieldIr> fields = const [],
  ArchetypeKind archetype = ArchetypeKind.entity,
  List<ZorphyNamedConstructorIr> namedConstructors = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: const ['id'],
  fields: fields,
  namedConstructors: namedConstructors,
);

String _emit(List<PolymorphicField> fields) => const PolymorphicClassEmitter()
    .emitNode(node: _leaf(r'$Order'), fields: fields);

void main() {
  test('fromTrusted snapshots a collection and is therefore not const', () {
    final code = _emit(const [
      PolymorphicField(name: 'id', type: 'String'),
      PolymorphicField(name: 'tags', type: 'List<String>'),
    ]);

    // The parameter is the caller's collection; the initializer takes the
    // unmodifiable copy, so a later mutation of the caller's list cannot
    // change the built instance (#1040, aligned across archetypes by #1137).
    expect(
      code,
      contains(
        'Order.fromTrusted({required this.id, required List<String> tags})',
      ),
    );
    expect(code, contains('tags = List<String>.unmodifiable(tags)'));
    // A constructor with an initializer list cannot be const.
    expect(code, isNot(contains('const Order.fromTrusted')));
  });

  test('a scalar-only fromTrusted stays const', () {
    final code = _emit(const [PolymorphicField(name: 'id', type: 'String')]);

    expect(code, contains('const Order.fromTrusted({required this.id})'));
  });

  test('a value named constructor is mirrored with its declaration', () {
    final node = _leaf(
      r'$Config',
      archetype: ArchetypeKind.value,
      namedConstructors: [
        ZorphyNamedConstructorIr(
          name: 'mockFirst',
          isFactory: false,
          isConst: true,
          parameters: [
            ZorphyUserParamIr(
              name: 'id',
              type: 'String',
              isNamed: true,
              isRequired: true,
              isOptionalPositional: false,
              defaultValue: null,
              isFieldFormal: true,
            ),
          ],
          initializers: ['note = null'],
          redirectTarget: null,
          documentation: ['/// Docs.'],
        ),
      ],
    );
    final code = const PolymorphicClassEmitter().emitNode(
      node: node,
      fields: const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'note', type: 'String?', isNullable: true),
      ],
    );

    expect(
      code,
      contains("const Config.mockFirst({required this.id}) : note = null;"),
    );
    expect(code, contains('/// Docs.'));
  });

  test('a typed field formal keeps its narrower declared type', () {
    final node = _leaf(
      r'$Narrow',
      archetype: ArchetypeKind.value,
      namedConstructors: [
        ZorphyNamedConstructorIr(
          name: 'onlyInt',
          isFactory: false,
          isConst: true,
          parameters: [
            ZorphyUserParamIr(
              name: 'n',
              type: 'int',
              isNamed: false,
              isRequired: false,
              isOptionalPositional: false,
              defaultValue: null,
              isFieldFormal: true,
            ),
          ],
          initializers: const [],
          redirectTarget: null,
          documentation: const [],
        ),
      ],
    );
    final code = const PolymorphicClassEmitter().emitNode(
      node: node,
      fields: const [PolymorphicField(name: 'n', type: 'num')],
    );

    expect(
      code,
      contains('const Narrow.onlyInt(int this.n);'),
      reason:
          'the field is `num` but the spec parameter accepts only `int`; '
          'dropping the type would widen the generated API',
    );
  });

  test('a redirect the generated target cannot accept is skipped', () {
    final node = _leaf(
      r'$Box',
      archetype: ArchetypeKind.value,
      namedConstructors: [
        ZorphyNamedConstructorIr(
          name: 'alias',
          isFactory: true,
          isConst: true,
          parameters: [
            ZorphyUserParamIr(
              name: 'value',
              type: 'int',
              isNamed: false,
              isRequired: true,
              isOptionalPositional: false,
              defaultValue: null,
            ),
          ],
          initializers: const [],
          redirectTarget: r'$Box.fromTrusted',
          documentation: const [],
        ),
      ],
    );
    final code = const PolymorphicClassEmitter().emitNode(
      node: node,
      fields: const [PolymorphicField(name: 'value', type: 'int')],
    );

    expect(
      code,
      isNot(contains('Box.alias(')),
      reason:
          'fromTrusted takes `{required this.value}`; a positional alias '
          'would not compile',
    );
  });

  test('an entity named constructor is not mirrored', () {
    final node = _leaf(
      r'$Row',
      namedConstructors: [
        ZorphyNamedConstructorIr(
          name: 'seeded',
          isFactory: false,
          isConst: true,
          parameters: [
            ZorphyUserParamIr(
              name: 'id',
              type: 'String',
              isNamed: true,
              isRequired: true,
              isOptionalPositional: false,
              defaultValue: null,
              isFieldFormal: true,
            ),
          ],
          initializers: const [],
          redirectTarget: null,
          documentation: const [],
        ),
      ],
    );
    final code = const PolymorphicClassEmitter().emitNode(
      node: node,
      fields: const [PolymorphicField(name: 'id', type: 'String')],
    );

    expect(code, isNot(contains('Row.seeded(')));
  });

  test(
    'a nullable collection is null-guarded, an explicit null stays null',
    () {
      final code = _emit(const [
        PolymorphicField(name: 'tags', type: 'List<String>', isNullable: true),
      ]);

      expect(
        code,
        contains(
          'tags = tags == null ? null : List<String>.unmodifiable(tags)',
        ),
      );
      // A nullable field is optional: `required this.tags` would reject the
      // null the field exists to allow.
      expect(code, isNot(contains('required this.tags')));
    },
  );
}
