// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_emit_stage.dart
// (AGENTS.md §3.9). class_emit_stage has no dedicated fast test before this
// file — it was only reachable through the slow analyzer-backed composer, so
// its L51/L120 `node.archetype == ArchetypeKind.entity` survivors survived
// every fast suite.
//
// Both lines guard the same behavior: a composite identity's key TYPE is
// declared once, on the hierarchy root, as a record typedef, but ONLY for an
// entity root with more than one principal-key component. The `!=` mutant
// drops the typedef, so the emitted source loses it. These tests pin the
// typedef through both entry points (`emit` for L51, `emitNode` for L120).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _name = r'$Order';

ZorphyNodeIr _entityRoot({
  List<String> principalKeyFields = const ['sellerId', 'sku'],
}) => ZorphyNodeIr(
  className: _name,
  qualifiedName: 'package:fixture/fixture.dart#$_name',
  cleanName: 'Order',
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'order',
  principalKeyFields: principalKeyFields,
  fields: const [],
  typeParameters: const [],
  computedGetters: const [],
);

const _fields = [
  PolymorphicField(name: 'sellerId', type: 'String'),
  PolymorphicField(name: 'sku', type: 'String', isNullable: true),
];

const _emitter = PolymorphicClassEmitter();

void main() {
  group('composite key typedef on the entity root (#1303)', () {
    test('emit declares the composite key typedef for a multi-field entity '
        'root (L51)', () {
      final code = _emitter.emit(
        root: _entityRoot(),
        fields: {_entityRoot().className: _fields},
      );
      // the != mutant (L51) omits this typedef
      expect(code, contains('typedef OrderKey = ('));
      expect(code, contains('String sellerId'));
      expect(code, contains('String? sku'));
    });

    test('emitNode declares the composite key typedef for a multi-field entity '
        'root (L120)', () {
      final code = _emitter.emitNode(node: _entityRoot(), fields: _fields);
      // the != mutant (L120) omits this typedef
      expect(code, contains('typedef OrderKey = ('));
      expect(code, contains('String sellerId'));
      expect(code, contains('String? sku'));
    });

    test('a single-key entity root emits no composite key typedef', () {
      final code = _emitter.emitNode(
        node: _entityRoot(principalKeyFields: const ['id']),
        fields: const [PolymorphicField(name: 'id', type: 'String')],
      );
      // the scalar identity short-circuit: no record typedef
      expect(code, isNot(contains('typedef OrderKey = (')));
      expect(code, contains('String get principalKey => id;'));
    });
  });

  group('extraMethods / extraFields keying (#1447)', () {
    final root = _entityRoot(principalKeyFields: const ['id']);

    Method extraMethod(String name) => Method((m) {
      m
        ..name = name
        ..returns = refer('int')
        ..body = const Code('return 1;');
    });

    Field extraField(String name) => Field((f) {
      f
        ..name = name
        ..static = true
        ..modifier = FieldModifier.constant
        ..type = refer('String')
        ..assignment = const Code("'x'");
    });

    test('a className-keyed map still lands on a qualified node', () {
      final code = _emitter.emit(
        root: root,
        fields: {
          root.className: const [PolymorphicField(name: 'id', type: 'String')],
        },
        extraMethods: {
          root.className: [extraMethod('classNameExtraMethod')],
        },
        extraFields: {
          root.className: [extraField('classNameExtraField')],
        },
      );

      expect(code, contains('classNameExtraMethod'));
      expect(code, contains('classNameExtraField'));
    });

    test('a qualified-keyed entry wins over the className fallback', () {
      final qualified = nodeMapKey(root);
      final code = _emitter.emit(
        root: root,
        fields: {
          qualified: const [PolymorphicField(name: 'id', type: 'String')],
        },
        extraMethods: {
          qualified: [extraMethod('qualifiedExtraMethod')],
          root.className: [extraMethod('classNameExtraMethod')],
        },
        extraFields: {
          qualified: [extraField('qualifiedExtraField')],
          root.className: [extraField('classNameExtraField')],
        },
      );

      expect(code, contains('qualifiedExtraMethod'));
      expect(code, contains('qualifiedExtraField'));
      expect(code, isNot(contains('classNameExtraMethod')));
      expect(code, isNot(contains('classNameExtraField')));
    });
  });
}
