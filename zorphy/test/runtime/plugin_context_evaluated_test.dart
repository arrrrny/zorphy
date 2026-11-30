import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/plugin/plugin_context.dart';

void main() {
  test('PluginField preserves values and nullable string form', () {
    const field = PluginField(name: 'name', type: 'String', isNullable: true);

    expect(field.name, 'name');
    expect(field.type, 'String');
    expect(field.isNullable, isTrue);
    expect(field.toString(), 'String? name');
    expect(
      const PluginField(name: 'id', type: 'int', isNullable: false).toString(),
      'int id',
    );
  });

  test('fromNode maps every non-union archetype and preserves metadata', () {
    const expected = {
      ArchetypeKind.entity: ZorphyArchetype.entity,
      ArchetypeKind.state: ZorphyArchetype.state,
      ArchetypeKind.intent: ZorphyArchetype.intent,
      ArchetypeKind.value: ZorphyArchetype.value,
    };

    for (final entry in expected.entries) {
      final context = PluginContext.fromNode(
        _node(
          r'$Product',
          archetype: entry.key,
          principalKey: 'id',
          fields: const [
            ZorphyFieldIr(name: 'id', type: 'String'),
            ZorphyFieldIr(name: 'note', type: 'String', isNullable: true),
            ZorphyFieldIr(name: 'owner', type: r'$Owner'),
          ],
        ),
      );

      expect(context.archetype, entry.value);
      expect(context.cleanName, 'Product');
      expect(context.principalKey, 'id');
      expect(context.isUnionRoot, isFalse);
      expect(context.isUnionVariant, isFalse);
      expect(context.fields.map((field) => field.name), [
        'id',
        'note',
        'owner',
      ]);
      expect(context.fields.map((field) => field.type), [
        'String',
        'String',
        'Owner',
      ]);
      expect(context.fields.map((field) => field.isNullable), [
        false,
        true,
        false,
      ]);
      expect(context.toString(), '${entry.value.name}:Product');
    }
  });

  test('fromNode maps union roots and variants from node hierarchy flags', () {
    final root = PluginContext.fromNode(
      _node(
        r'$Status',
        archetype: ArchetypeKind.value,
        isUnion: true,
        sealedRoot: true,
      ),
    );
    final variant = PluginContext.fromNode(
      _node(r'$Done', archetype: ArchetypeKind.value, isUnion: true),
    );

    expect(root.archetype, ZorphyArchetype.union);
    expect(root.isUnionRoot, isTrue);
    expect(root.isUnionVariant, isFalse);
    expect(variant.archetype, ZorphyArchetype.union);
    expect(variant.isUnionRoot, isFalse);
    expect(variant.isUnionVariant, isTrue);
  });

  test('a non-union sealed node is not a union root or variant', () {
    final context = PluginContext.fromNode(
      _node(r'$Entity', archetype: ArchetypeKind.entity, sealedRoot: true),
    );

    expect(context.archetype, ZorphyArchetype.entity);
    expect(context.principalKey, isNull);
    expect(context.isUnionRoot, isFalse);
    expect(context.isUnionVariant, isFalse);
  });

  test('fromNode exposes an immutable ordered field snapshot', () {
    final source = <ZorphyFieldIr>[
      const ZorphyFieldIr(name: 'id', type: 'String'),
    ];
    final context = PluginContext.fromNode(
      _node(r'$Product', archetype: ArchetypeKind.entity, fields: source),
    );
    source.add(const ZorphyFieldIr(name: 'later', type: 'int'));

    expect(context.fields, hasLength(1));
    expect(
      () => context.fields.add(
        const PluginField(name: 'extra', type: 'int', isNullable: false),
      ),
      throwsUnsupportedError,
    );
  });
}

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  bool isUnion = false,
  bool sealedRoot = false,
  String? principalKey,
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: className.substring(1),
  archetype: archetype,
  isSealedRoot: sealedRoot,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  isUnion: isUnion,
  principalKey: principalKey,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: className.substring(1).toLowerCase(),
  fields: fields,
);
