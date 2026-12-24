// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_field_helpers.dart:
// the collection-shape predicates, exercised through the emitted constructor.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf(String className) => ZorphyNodeIr(
  className: className,
  cleanName: concreteTypeName(className),
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: const ['id'],
);

String _emit(PolymorphicField field) => const PolymorphicClassEmitter()
    .emitNode(node: _leaf(r'$Order'), fields: [field]);

ZorphyNodeIr _typedNode(String className, List<String> typeParameters) =>
    ZorphyNodeIr(
      className: className,
      cleanName: concreteTypeName(className),
      archetype: ArchetypeKind.entity,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: concreteTypeName(className).toLowerCase(),
      principalKeyFields: const ['id'],
      typeParameters: typeParameters,
    );

String _emitNode(ZorphyNodeIr node, PolymorphicField field) =>
    const PolymorphicClassEmitter().emitNode(node: node, fields: [field]);

void main() {
  test('a generator-prefixed element type is lowered in the snapshot', () {
    // `List<$Address>` names a type the generated library cannot resolve, so
    // the helper lowers it exactly like the storage field does (#285 review).
    final code = _emit(
      const PolymorphicField(name: 'items', type: r'List<$Address>'),
    );

    expect(code, contains('items = List<Address>.unmodifiable(items)'));
  });

  test('only the OUTER nullable suffix is stripped', () {
    // The inner `?` belongs to the element type; dropping it would make the
    // copy reject its own declared parameter (#285 review).
    final code = _emit(
      const PolymorphicField(
        name: 'byId',
        type: 'Map<String, int?>?',
        isNullable: true,
      ),
    );

    expect(
      code,
      contains(
        'byId = byId == null ? null : Map<String, int?>.unmodifiable(byId)',
      ),
    );
  });

  test('a scalar is not snapshotted', () {
    final code = _emit(const PolymorphicField(name: 'id', type: 'String'));

    expect(code, isNot(contains('unmodifiable')));
  });

  test('a declared collection compares by content (#1303)', () {
    final code = _emit(
      const PolymorphicField(name: 'tags', type: 'List<String>'),
    );
    expect(code, contains('ZorphyCollections.hash(tags)'));
  });

  test('a type-parameter field compares by content (#1303)', () {
    final code = _emitNode(
      _typedNode(r'$Box', const ['T']),
      const PolymorphicField(name: 'value', type: 'T'),
    );
    expect(code, contains('ZorphyCollections.hash(value)'));
  });

  test('a bounded type-parameter field compares by content (#1303)', () {
    final code = _emitNode(
      _typedNode(r'$Box2', const ['T extends Comparable']),
      const PolymorphicField(name: 'value', type: 'T'),
    );
    expect(code, contains('ZorphyCollections.hash(value)'));
  });

  test('a non-collection type ending in > is not snapshotted or content-compared (#1303)', () {
    final code = _emit(
      const PolymorphicField(name: 'x', type: 'NotACollection<String>'),
    );
    expect(code, isNot(contains('unmodifiable')));
    expect(code, isNot(contains('ZorphyCollections.hash')));
  });
}
