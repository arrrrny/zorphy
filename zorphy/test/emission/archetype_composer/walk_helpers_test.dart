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
}) => ZorphyNodeIr(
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

/// A generic pruned `<generic><T>` plus a non-generic `Holder` whose single
/// field is [fieldType] (written with [generic] in place of the bare type);
/// composing must throw because the field's wire base is the pruned generic.
void expectThrowsForFieldType(String generic, String fieldType) {
  final ir = _ir([
    _node('\$$generic', typeParameters: const ['T']),
    _node(r'$Holder', fields: [_fld('value', fieldType)]),
  ]);
  expect(
    () => const ArchetypeComposer().compose(ir),
    throwsA(
      isA<ArgumentError>().having(
        (e) => e.message,
        'message',
        contains('sits inside a generic subtree'),
      ),
    ),
    reason:
        'field "$fieldType" bases on the pruned generic $generic and must throw',
  );
}

void main() {
  test('nullable generic field is pruned (nullable strip)', () {
    expectThrowsForFieldType('Box', 'Box?');
  });

  test('Map<String, Generic> field is pruned (2-arg unwrap)', () {
    expectThrowsForFieldType('Box', 'Map<String, Box>');
  });

  test('List<Generic> field is pruned (List unwrap)', () {
    expectThrowsForFieldType('Box', 'List<Box>');
  });

  test('List<Generic?> field is pruned (final nullable strip)', () {
    expectThrowsForFieldType('Box', 'List<Box?>');
  });

  test('Map<String, Generic?> field is pruned (final strip + split)', () {
    expectThrowsForFieldType('Box', 'Map<String, Box?>');
  });

  // Longer generic names expose off-by-one/substring-argument mutations in the
  // unwrap that a short name like `Box` can mask.
  test('long generic: Map<String, PrunedGeneric> is pruned', () {
    expectThrowsForFieldType('PrunedGeneric', 'Map<String, PrunedGeneric>');
  });
  test('long generic: List<PrunedGeneric> is pruned', () {
    expectThrowsForFieldType('PrunedGeneric', 'List<PrunedGeneric>');
  });
  test('long generic: PrunedGeneric? is pruned', () {
    expectThrowsForFieldType('PrunedGeneric', 'PrunedGeneric?');
  });
  test('long generic: Map<String, PrunedGeneric?> is pruned', () {
    expectThrowsForFieldType('PrunedGeneric', 'Map<String, PrunedGeneric?>');
  });

  test('a non-Map generic ending with > is not unwrapped as a Map', () {
    final ir = _ir([
      _node('\$Box', typeParameters: const ['T']),
      _node('\$Pair', typeParameters: const ['A', 'B']),
      _node(
        r'$Holder',
        fields: [_fld('id', 'String'), _fld('value', 'Pair<Box, Box>')],
      ),
    ]);
    expect(() => const ArchetypeComposer().compose(ir), returnsNormally);
  });
}
