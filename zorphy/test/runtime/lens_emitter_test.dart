// Unit tests for the IR-native typed-lens emitter (ISSUE-0230).
//
// `LensEmitter` reads a hand-built [PolymorphicIr] — the same pure data shape
// `HierarchyResolver` produces — and emits, for every concrete non-generic
// node (except intents), a `final class <Name>Lenses` carrying one
// `ZorphyLens<Name, Field>` getter per writable field plus the private static
// tear-off helpers those getters reference, and the `static const lenses`
// registry field the composer splices into the generated class.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/lens_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _field(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  bool sealedRoot = false,
  bool concreteLeaf = true,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<String> typeParameters = const [],
}) {
  return ZorphyNodeIr(
    className: className,
    qualifiedName: 'test.dart#$className',
    cleanName: concreteTypeName(className),
    archetype: archetype,
    isSealedRoot: sealedRoot,
    isAbstractIntermediate: !sealedRoot && !concreteLeaf,
    isConcreteLeaf: concreteLeaf,
    superTypes: superTypes,
    directSubTypes: const [],
    allConcreteLeaves: const [],
    discriminatorKey: 'discriminator',
    discriminatorValue: concreteTypeName(className).toLowerCase(),
    fields: fields,
    typeParameters: typeParameters,
  );
}

/// A standalone `@ZorphyValue` with two fields — the canonical lens case.
final product = _node(
  r'$Product',
  archetype: ArchetypeKind.value,
  fields: [_field('id', 'String'), _field('price', 'double')],
);

/// A sealed entity root: abstract, no `copyWith` — declined.
final eventRoot = _node(
  r'$Event',
  archetype: ArchetypeKind.entity,
  sealedRoot: true,
  concreteLeaf: false,
  fields: [_field('eventId', 'String')],
);

/// An abstract intermediate carrying its own field — also declined.
final deployIntermediate = _node(
  r'$DeployEvent',
  archetype: ArchetypeKind.entity,
  concreteLeaf: false,
  superTypes: [eventRoot],
  fields: [_field('environment', 'String')],
);

/// A concrete leaf: its Lenses class carries its own field AND the inherited
/// ones from [deployIntermediate] and [eventRoot].
final rollbackLeaf = _node(
  r'$RollbackEvent',
  archetype: ArchetypeKind.entity,
  superTypes: [deployIntermediate, eventRoot],
  fields: [_field('fromVersion', 'String')],
);

/// An intent node — emitted by `IntentEmitter`, carries no `copyWith`, so the
/// lens emitter must decline it (its lens `get` would reference a member that
/// does not exist).
final payIntent = _node(
  r'$PayIntent',
  archetype: ArchetypeKind.intent,
  fields: [_field('amount', 'double')],
);

/// A generic value — no Lenses class (a static getter cannot bind `T`).
final box = _node(
  r'$Box',
  archetype: ArchetypeKind.value,
  typeParameters: ['T'],
  fields: [_field('value', 'T')],
);

/// A standalone `@ZorphyState` — NOT declined: unlike the Fields emitter, the
/// lens surface covers every concrete non-generic non-intent node.
final readyState = _node(
  r'$ReadyState',
  archetype: ArchetypeKind.state,
  fields: [_field('label', 'String')],
);

/// A node whose model already declares a member named `lenses` — the registry
/// field moves to `lensesView` (rename-instead-of-collide).
final lensNamed = _node(
  r'$LensNamed',
  archetype: ArchetypeKind.value,
  fields: [_field('lenses', 'String')],
);

/// A node occupying every registry candidate — it gets NO registry field, but
/// still a compiling Lenses class.
final crowded = _node(
  r'$Crowded',
  archetype: ArchetypeKind.value,
  fields: [
    _field('lenses', 'String'),
    _field('lensesView', 'String'),
    _field(r'$$lenses', 'String'),
  ],
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

String _emitClasses(PolymorphicIr ir) =>
    ZorphyEmitter().emitSpecs(const LensEmitter().lensClasses(ir));

Map<String, Object?> _registry(PolymorphicIr ir) {
  final fields = const LensEmitter().registryFields(ir);
  return {for (final e in fields.entries) e.key: e.value.name};
}

void main() {
  group('LensEmitter', () {
    test('emits a final <Name>Lenses class for a concrete value node', () {
      final code = _emitClasses(_ir([product]));
      expect(code, contains('final class ProductLenses'));
      expect(code, contains('const ProductLenses();'));
      expect(
        code,
        contains('/// Typed lenses over [Product] — one per writable field.'),
        reason: 'the class doc names the modeled class',
      );
    });

    test('emits one ZorphyLens getter per field with its pointer path', () {
      final code = _emitClasses(_ir([product]));
      expect(code, contains('ZorphyLens<Product, String> get id =>'));
      expect(code, contains('ZorphyLens<Product, double> get price =>'));
      expect(code, contains("path: '/id'"));
      expect(code, contains("path: '/price'"));
      expect(code, contains('get: _getId'));
      expect(code, contains('set: _setId'));
    });

    test('emits private tear-off helpers routing through copyWith', () {
      final code = _emitClasses(_ir([product]));
      expect(code, contains('static String _getId(Product root) => root.id;'));
      expect(
        code,
        contains(
          'static Product _setId(Product root, String value) => '
          'root.copyWith(id: value);',
        ),
      );
    });

    test('emits nullable field types as nullable', () {
      final note = _node(
        r'$Note',
        archetype: ArchetypeKind.value,
        fields: [_field('body', 'String', nullable: true)],
      );
      final code = _emitClasses(_ir([note]));
      expect(code, contains('ZorphyLens<Note, String?>'));
    });

    test('includes inherited fields, nearest declaration winning', () {
      final code = _emitClasses(_ir([rollbackLeaf]));
      expect(
        code,
        contains('ZorphyLens<RollbackEvent, String> get fromVersion'),
      );
      expect(
        code,
        contains('ZorphyLens<RollbackEvent, String> get environment'),
      );
      expect(code, contains("path: '/eventId'"));
    });

    test('declines sealed roots and abstract intermediates', () {
      final code = _emitClasses(_ir([eventRoot, deployIntermediate]));
      expect(code, isEmpty);
    });

    test('declines intent nodes', () {
      final code = _emitClasses(_ir([payIntent]));
      expect(code, isNot(contains('PayIntentLenses')));
      expect(_registry(_ir([payIntent])), isEmpty);
    });

    test('declines generic nodes', () {
      final code = _emitClasses(_ir([box]));
      expect(code, isNot(contains('BoxLenses')));
    });

    test('emits Lenses for a @ZorphyState concrete leaf', () {
      final code = _emitClasses(_ir([readyState]));
      expect(code, contains('final class ReadyStateLenses'));
    });

    test('a node with no fields gets no Lenses class and no registry', () {
      final empty = _node(r'$Empty', archetype: ArchetypeKind.entity);
      final ir = _ir([empty]);
      expect(const LensEmitter().lensClasses(ir), isEmpty);
      expect(const LensEmitter().registryFields(ir), isEmpty);
    });

    test('registry field is the static const lenses keyed by className', () {
      final ir = _ir([product]);
      final fields = const LensEmitter().registryFields(ir);
      expect(fields.keys, [r'$Product']);
      final code = ZorphyEmitter().emitSpecs(fields.values.toList());
      expect(code, contains('ProductLenses lenses = ProductLenses();'));
    });

    test('a model member named `lenses` moves the registry to lensesView', () {
      expect(_registry(_ir([lensNamed])), {r'$LensNamed': 'lensesView'});
    });

    test('every candidate taken means no registry, not a broken class', () {
      final ir = _ir([crowded]);
      expect(const LensEmitter().registryFields(ir), isEmpty);
      expect(_emitClasses(ir), contains('final class CrowdedLenses'));
    });

    test('helper names stay unique across same-cased fields', () {
      final tricky = _node(
        r'$Tricky',
        archetype: ArchetypeKind.value,
        fields: [_field('title', 'String'), _field('Title', 'String')],
      );
      final code = _emitClasses(_ir([tricky]));
      expect(RegExp(r'\b_getTitle\b').allMatches(code).length, 2);
      expect(RegExp(r'\b_setTitle\b').allMatches(code).length, 2);
      expect(code, contains('__getTitle'));
      expect(code, contains('__setTitle'));
    });
  });
}
