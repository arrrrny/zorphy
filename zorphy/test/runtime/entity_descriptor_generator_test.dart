// Unit tests for the IR-native entity descriptor emitter (issue #251 /
// ZRP-003, mutation-coverage row 39).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_descriptor_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
  String? principalKey = 'id',
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKey: principalKey,
  fields: fields,
  typeParameters: typeParameters,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

Map<String, Field> _fields(PolymorphicIr ir) =>
    EntityDescriptorGenerator(ir).descriptorFields();

String _render(PolymorphicIr ir) => ZorphyEmitter().emitSpecs(
  EntityDescriptorGenerator(ir).descriptorClasses(),
);

void main() {
  group('EntityDescriptorGenerator', () {
    test(
      'non-roots, non-entities, generics and key-less nodes are skipped',
      () {
        final root = _node(r'$Base', concreteLeaf: false);
        final child = _node(
          r'$Child',
          superTypes: [root],
          fields: [_fld('id', 'String')],
        );
        final ir = _ir([
          _node(r'$SomeIntent', archetype: ArchetypeKind.intent),
          _node(r'$Generic', typeParameters: ['T']),
          child,
          _node(
            r'$Keyless',
            principalKey: null,
            fields: [_fld('id', 'String')],
          ),
          _node(r'$Plain', fields: [_fld('id', 'String')]),
        ]);
        // `$Base` itself is NOT in the ir — a key-carrying entity root without
        // type parameters or super types IS emittable.
        expect(_fields(ir).keys, [r'$Plain']);
        expect(EntityDescriptorGenerator(ir).descriptorClasses(), hasLength(1));
      },
    );

    test('the registry field is a static const typed by the clean name, keyed '
        'by the raw className', () {
      final product = _node(
        r'$Product',
        fields: [_fld('id', 'String'), _fld('name', 'String')],
      );
      final registry = _fields(_ir([product]));
      expect(registry.keys, [r'$Product']);
      final rendered = ZorphyEmitter().emitSpecs(registry.values.toList());
      expect(
        rendered,
        contains(
          'static const ZorphyEntityDescriptor<Product> descriptor = '
          '_ProductDescriptor._();',
        ),
      );
    });

    test('occupied candidate names move the field down the list, and a fully '
        'occupied node still gets its class', () {
      final first = _node(
        r'$A',
        fields: [_fld('descriptor', 'int'), _fld('id', 'String')],
      );
      final second = _node(
        r'$B',
        fields: [
          _fld('descriptor', 'int'),
          _fld('entityDescriptor', 'int'),
          _fld('id', 'String'),
        ],
      );
      final third = _node(
        r'$C',
        fields: [
          _fld('descriptor', 'int'),
          _fld('entityDescriptor', 'int'),
          _fld(r'$$descriptor', 'int'),
          _fld('id', 'String'),
        ],
      );
      final registry = _fields(_ir([first, second, third]));
      expect(
        ZorphyEmitter().emitSpecs([registry[r'$A']!]),
        contains('ZorphyEntityDescriptor<A> entityDescriptor ='),
      );
      expect(
        ZorphyEmitter().emitSpecs([registry[r'$B']!]),
        contains(r'ZorphyEntityDescriptor<B> $$descriptor ='),
      );
      expect(registry.containsKey(r'$C'), isFalse);
      // The class has no name clash to dodge — it is still emitted.
      expect(_render(_ir([third])), contains('final class _CDescriptor'));
    });

    test('the class skeleton is a final private-const holder', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      expect(
        code,
        contains(
          'final class _ProductDescriptor implements '
          'ZorphyEntityDescriptor<Product> {',
        ),
      );
      expect(code, contains('const _ProductDescriptor._();'));
      expect(code, contains('String get typeName'));
      expect(code, contains("return 'Product';"));
      expect(
        code,
        contains('reflection-free descriptor for [Product] (issue #251)'),
      );
    });

    test('the principal key write bridge casts to the declared type', () {
      final product = _node(
        r'$Product',
        fields: [_fld('id', 'String'), _fld('note', 'String', nullable: true)],
      );
      final code = _render(_ir([product]));
      expect(code, contains('Field<Product, Object?>('));
      expect(code, contains('(entity) => entity.id'));
      expect(
        code,
        contains('(entity, value) => entity.copyWith(id: value as String)'),
      );
    });

    test('payload fields keep nullability and drop the \$ marker in casts', () {
      final product = _node(
        r'$Product',
        fields: [
          _fld('id', 'String'),
          _fld('note', 'String', nullable: true),
          _fld('tier', r'$Tier'),
        ],
      );
      final code = _render(_ir([product]));
      expect(
        code,
        contains('(entity, value) => entity.copyWith(note: value as String?)'),
      );
      expect(
        code,
        contains('(entity, value) => entity.copyWith(tier: value as Tier)'),
      );
    });

    test('a standalone entity diffs through its own patch', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      expect(
        _render(_ir([product])),
        contains('return ProductPatch.diff(previous, next);'),
      );
    });

    test('a hierarchy root dispatches diff per runtime leaf and refuses '
        'cross-leaf changes', () {
      final click = _node(r'$Click', fields: [_fld('id', 'String')]);
      final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
      final root = _node(
        r'$Event',
        concreteLeaf: false,
        directSubTypes: [click, hover],
        allConcreteLeaves: [click, hover],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('if (previous is Click && next is Click) {'));
      expect(code, contains('return ClickPatch.diff(previous, next);'));
      expect(code, contains('if (previous is Hover && next is Hover) {'));
      expect(code, contains('return HoverPatch.diff(previous, next);'));
      expect(code, contains('throw ArgumentError.value('));
      expect(code, contains(r"'next',"));
      expect(code, contains('Event.descriptor.diff cannot represent'));
      expect(code, contains(r'from ${previous.runtimeType}'));
      expect(code, contains('a patch cannot change the runtime subtype.'));
    });

    test('generic leaves take no diff arm — an all-generic root delegates to '
        'its own patch', () {
      final leaf = _node(
        r'$Data',
        typeParameters: ['T'],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Slice',
        concreteLeaf: false,
        directSubTypes: [leaf],
        allConcreteLeaves: [leaf],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('return SlicePatch.diff(previous, next);'));
      expect(code, isNot(contains('previous is Data')));
    });

    test('a sealed root rebuilds through a switch over concrete leaves below '
        'intermediates', () {
      final inner = _node(r'$Inner', fields: [_fld('id', 'String')]);
      final generic = _node(
        r'$Gen',
        typeParameters: ['T'],
        fields: [_fld('id', 'String')],
      );
      final subs = <ZorphyNodeIr>[inner, generic];
      final stage = _node(r'$Stage', concreteLeaf: false, directSubTypes: subs);
      final root = _node(
        r'$Hub',
        concreteLeaf: false,
        directSubTypes: [stage],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('switch (entity) {'));
      expect(
        code,
        contains('Inner _node => _node.copyWith(id: value as String)'),
      );
      expect(code, isNot(contains('Gen _node')));
      expect(code, isNot(contains('Stage _node')));
    });

    test(
      'a root with no emittable leaf writes through the entity unchanged',
      () {
        final leaf = _node(
          r'$Only',
          typeParameters: ['T'],
          fields: [_fld('id', 'String')],
        );
        final root = _node(
          r'$Vault',
          concreteLeaf: false,
          directSubTypes: [leaf],
          fields: [_fld('id', 'String')],
        );
        final code = _render(_ir([root]));
        expect(code, contains('(entity, value) => entity,'));
      },
    );

    test('the wire seams delegate to the generated static surface', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      expect(code, contains('return patch.apply(entity);'));
      expect(code, contains('return entity.toWire();'));
      expect(code, contains('return Product.fromWire(raw);'));
      expect(code, contains('return base.compose(next);'));
      expect(code, contains('return entity.id;'));
    });

    test('fieldByPath tolerates missing slashes and conflictingPaths '
        'intersects wire keys', () {
      final product = _node(r'$Product', fields: [_fld('id', 'String')]);
      final code = _render(_ir([product]));
      expect(code, contains("jsonPointer.startsWith('/')"));
      expect(code, contains('? jsonPointer.substring(1)'));
      expect(code, contains(': jsonPointer;'));
      expect(code, contains('if (field.name == name) return field;'));
      expect(code, contains('final mine = a.toWire().keys.toSet();'));
      expect(code, contains('final theirs = b.toWire().keys.toSet();'));
      expect(code, contains(r"'/$key'"));
    });

    test('every emittable entity gets a class and a registry entry', () {
      final a = _node(r'$Alpha', fields: [_fld('id', 'String')]);
      final b = _node(r'$Beta', fields: [_fld('id', 'String')]);
      final ir = _ir([a, b]);
      expect(_fields(ir).keys, [r'$Alpha', r'$Beta']);
      final code = _render(ir);
      expect(code, contains('final class _AlphaDescriptor'));
      expect(code, contains('final class _BetaDescriptor'));
    });
  });
}
