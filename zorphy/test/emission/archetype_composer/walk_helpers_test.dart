// Paired test for
// zorphy/lib/src/emission/archetype_composer/walk_helpers.dart: the pruned-
// generic wire guard. `_wireTypeBase` unwraps nullable / `List<>` / `Map<K,V>`
// to the bare type the guard compares against `prunedNames`; a field whose base
// is a generic (pruned, not emitted) node must make the composer throw. Each
// shape is its own case so a mutation in one unwrapping step is isolated.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _node(
  String className, {
  List<String> typeParameters = const [],
  List<ZorphyFieldIr> fields = const [],
}) =>
    ZorphyNodeIr(
      className: className,
      qualifiedName: 'test.dart#$className',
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
      fields: fields,
      typeParameters: typeParameters,
    );

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

/// A generic pruned `Box<T>` plus a non-generic `Holder` whose single field is
/// [fieldType]; composing must throw because the field's wire base is the
/// pruned generic `Box`.
void expectThrowsForFieldType(String fieldType) {
  final ir = _ir([
    _node(r'$Box', typeParameters: const ['T']),
    _node(r'$Holder', fields: [_fld('value', fieldType)]),
  ]);
  expect(
    () => const ArchetypeComposer().compose(ir),
    throwsA(isA<ArgumentError>()),
    reason: 'field "$fieldType" bases on the pruned generic Box and must throw',
  );
}

void main() {
  test('nullable generic field is pruned (nullable strip)', () {
    expectThrowsForFieldType('Box?');
  });

  test('Map<String, Generic> field is pruned (2-arg unwrap)', () {
    expectThrowsForFieldType('Map<String, Box>');
  });

  test('List<Generic> field is pruned (List unwrap)', () {
    expectThrowsForFieldType('List<Box>');
  });

  test('List<Generic?> field is pruned (final nullable strip)', () {
    expectThrowsForFieldType('List<Box?>');
  });

  test('Map<String, Generic?> field is pruned (final strip + split)', () {
    expectThrowsForFieldType('Map<String, Box?>');
  });
}