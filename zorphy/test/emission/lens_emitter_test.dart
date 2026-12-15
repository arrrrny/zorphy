// Paired test for zorphy/lib/src/emission/lens_emitter.dart: the registry
// field and the `<Name>Lenses` accessor class, including the #1137 intent
// inclusion and the registry-name fallback.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/lens_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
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
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

void main() {
  test('a concrete intent gets a lens registry and accessor class (#1137)', () {
    // Every archetype, intents included, rebuilds through `copyWith`, so the
    // lens surface covers it.
    final node = _node(
      r'$SkuIntent',
      archetype: ArchetypeKind.intent,
      fields: [const ZorphyFieldIr(name: 'sku', type: 'String')],
    );
    final ir = _ir([node]);
    const emitter = LensEmitter();

    final registry = emitter.registryFields(ir)[r'$SkuIntent'];
    expect(registry, isNotNull);
    expect(
      ZorphyEmitter().emitSpecs([registry!]),
      contains('static const SkuIntentLenses lenses = SkuIntentLenses();'),
    );
    expect(
      ZorphyEmitter().emitSpecs(emitter.lensClasses(ir)),
      contains('final class SkuIntentLenses'),
    );
  });

  test('a field named lenses moves the registry to lensesView', () {
    final node = _node(
      r'$Product',
      fields: [const ZorphyFieldIr(name: 'lenses', type: 'String')],
    );

    final registry = const LensEmitter().registryFields(_ir([node]));

    expect(
      ZorphyEmitter().emitSpecs([registry[r'$Product']!]),
      contains('static const ProductLenses lensesView = ProductLenses();'),
    );
  });

  test('a node with no writable field gets no registry', () {
    final node = _node(r'$Empty');

    expect(const LensEmitter().registryFields(_ir([node])), isEmpty);
    expect(const LensEmitter().lensClasses(_ir([node])), isEmpty);
  });
}
