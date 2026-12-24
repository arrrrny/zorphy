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

ZorphyNodeIr _leafWithParams(String className, List<String> params) =>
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
      typeParameters: params,
    );

String _emitParams(
  PolymorphicField field, {
  List<String> params = const [r'T extends Bound'],
}) => const PolymorphicClassEmitter().emitNode(
  node: _leafWithParams(r'$Order', params),
  fields: [field],
);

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

  test('a type-parameter field with an extends bound is content-compared', () {
    // Kills the `\s+` -> `\s-` regex mutant (L23 add) and the `name == bare`
    // -> `!=` mutant (L26): the bound must still split to the bare `T`.
    final code = _emitParams(const PolymorphicField(name: 'value', type: 'T'));
    expect(code, contains('ZorphyCollections.equals(this.value, other.value)'));
    expect(code, isNot(contains('unmodifiable')));
  });

  test('a partial List<String (no close) is not treated as a collection', () {
    // Kills the `&&` -> `||` and negated-`endsWith` mutants (L54 and/if.end):
    // startsWith but not endsWith must NOT snapshot or content-compare.
    final code = _emit(const PolymorphicField(name: 'x', type: 'List<String'));
    expect(code, isNot(contains('unmodifiable')));
    expect(code, contains('this.x == other.x'));
  });

  test('a partial Set<String (no close) is not treated as a collection', () {
    final code = _emit(const PolymorphicField(name: 'x', type: 'Set<String'));
    expect(code, isNot(contains('unmodifiable')));
    expect(code, contains('this.x == other.x'));
  });

  test('a partial Map<String (no close) is not treated as a collection', () {
    final code = _emit(const PolymorphicField(name: 'x', type: 'Map<String'));
    expect(code, isNot(contains('unmodifiable')));
    expect(code, contains('this.x == other.x'));
  });

  test('a collection field compares by content', () {
    // Kills the `!= null` -> `== null` mutant (L33 neq): a collection-only
    // field must still content-compare via the left disjunct.
    final code = _emit(
      const PolymorphicField(name: 'xs', type: 'List<String>'),
    );
    expect(code, contains('ZorphyCollections.equals(this.xs, other.xs)'));
  });

  test('a type-parameter field with a super keyword is content-compared', () {
    // Kills the `|super|` -> `|!(super)|` regex mutant (L23 or_chain): the
    // `super` keyword must still split to the bare `T`. A full `super Bound`
    // bound can't be emitted (the formatter rejects it), so the bare `super`
    // keyword exercises the same split.
    final code = _emitParams(
      const PolymorphicField(name: 'value', type: 'T'),
      params: const [r'T super'],
    );
    expect(code, contains('ZorphyCollections.equals(this.value, other.value)'));
    expect(code, isNot(contains('unmodifiable')));
  });

  test('a type-parameter field compares by content (#1303)', () {
    final code = _emitParams(
      const PolymorphicField(name: 'value', type: 'T'),
      params: const ['T'],
    );
    expect(code, contains('ZorphyCollections.hash(value)'));
  });

  test('a bounded type-parameter field compares by content (#1303)', () {
    final code = _emitParams(
      const PolymorphicField(name: 'value', type: 'T'),
      params: const ['T extends Comparable'],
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
