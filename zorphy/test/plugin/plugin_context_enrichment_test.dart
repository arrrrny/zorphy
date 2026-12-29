// TDD for issue #1461 (option A — wire it up): enrich the plugin-facing
// [PluginContext]/[PluginField] with the facets the IR already carries —
// `principalKeyFields` (composite identity), `wireName`, `isIgnored`,
// `isEnum`, `isRedacted`, `mockHint` and `typeParameters` — so a third-party
// plugin sees everything the generators see.
//
// RED first: `pluginContextFromNode` does not yet populate these, and
// `PluginContext`/`PluginField` do not yet declare them.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zorphy/src/archetype.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/plugin/plugin_context.dart';
import 'package:zorphy/src/plugin/plugin_context_from_node.dart';

ZorphyFieldIr _field(
  String name,
  String type, {
  bool nullable = false,
  String? wireName,
  bool isIgnored = false,
  bool isEnum = false,
  bool isRedacted = false,
  ZorphyMock? mockHint,
}) => ZorphyFieldIr(
  name: name,
  type: type,
  isNullable: nullable,
  wireName: wireName,
  isIgnored: isIgnored,
  isEnum: isEnum,
  isRedacted: isRedacted,
  mockHint: mockHint,
);

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  List<String> principalKeyFields = const <String>[],
  List<ZorphyFieldIr> fields = const <ZorphyFieldIr>[],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: className.replaceAll(r'$', ''),
  archetype: archetype,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  isUnion: false,
  principalKeyFields: principalKeyFields,
  superTypes: const <ZorphyNodeIr>[],
  directSubTypes: const <ZorphyNodeIr>[],
  allConcreteLeaves: const <ZorphyNodeIr>[],
  discriminatorKey: 'kind',
  discriminatorValue: className.replaceAll(r'$', '').toLowerCase(),
  fields: fields,
);

void main() {
  group('PluginContext.principalKeyFields', () {
    test(
      'a scalar principal key yields one field name and the scalar alias',
      () {
        final context = pluginContextFromNode(
          _node(
            r'$Product',
            archetype: ArchetypeKind.entity,
            principalKeyFields: const <String>['id'],
            fields: [_field('id', 'String')],
          ),
        );

        expect(context.principalKeyFields, ['id']);
        // The scalar convenience stays; it agrees with the single-field list.
        expect(context.principalKey, 'id');
      },
    );

    test('a composite principal key yields every component in order', () {
      final context = pluginContextFromNode(
        _node(
          r'$OrderLine',
          archetype: ArchetypeKind.entity,
          principalKeyFields: const <String>['sellerId', 'sku'],
          fields: [_field('sellerId', 'String'), _field('sku', 'String')],
        ),
      );

      expect(context.principalKeyFields, ['sellerId', 'sku']);
      // No scalar identity for a composite — the alias stays null.
      expect(context.principalKey, isNull);
    });

    test('a node outside an entity hierarchy has no principal key fields', () {
      final context = pluginContextFromNode(
        _node(
          r'$Greeting',
          archetype: ArchetypeKind.value,
          fields: [_field('message', 'String')],
        ),
      );

      expect(context.principalKeyFields, isEmpty);
      expect(context.principalKey, isNull);
    });
  });

  group('PluginField enrichment', () {
    test('carries wireName, isIgnored, isEnum, isRedacted and mockHint', () {
      final context = pluginContextFromNode(
        _node(
          r'$Product',
          archetype: ArchetypeKind.entity,
          principalKeyFields: const <String>['id'],
          fields: [
            _field('id', 'String'),
            _field(
              'secret',
              'String',
              wireName: 'hidden',
              isIgnored: true,
              isRedacted: true,
              mockHint: const ZorphyMock(preset: ZorphyMockPresets.uuid),
            ),
            _field('status', 'OrderStatus', isEnum: true),
            _field('legacy', 'String', isIgnored: true),
          ],
        ),
      );

      final byName = {for (final f in context.fields) f.name: f};

      final secret = byName['secret']!;
      expect(secret.wireName, 'hidden');
      expect(secret.isIgnored, isTrue);
      expect(secret.isRedacted, isTrue);
      expect(secret.isEnum, isFalse);
      expect(secret.mockHint, const ZorphyMock(preset: ZorphyMockPresets.uuid));
      expect(secret.typeParameters, isEmpty);

      final status = byName['status']!;
      expect(status.isEnum, isTrue);
      expect(status.wireName, isNull);
      expect(status.isIgnored, isFalse);

      final legacy = byName['legacy']!;
      expect(legacy.isIgnored, isTrue);
      expect(legacy.isRedacted, isFalse);

      // The plain identity field: no overrides, nothing ignored.
      final id = byName['id']!;
      expect(id.wireName, isNull);
      expect(id.isIgnored, isFalse);
      expect(id.isRedacted, isFalse);
      expect(id.isEnum, isFalse);
      expect(id.mockHint, isNull);
    });
  });

  group('PluginField.typeParameters', () {
    test('a generic field exposes its top-level type arguments', () {
      final context = pluginContextFromNode(
        _node(
          r'$Box',
          archetype: ArchetypeKind.value,
          fields: [
            _field('items', 'List<Order>'),
            _field('pair', 'Map<String, int>'),
          ],
        ),
      );

      final byName = {for (final f in context.fields) f.name: f};
      expect(byName['items']!.typeParameters, ['Order']);
      expect(byName['pair']!.typeParameters, ['String', 'int']);
    });

    test('a non-generic field has empty typeParameters', () {
      final context = pluginContextFromNode(
        _node(
          r'$Plain',
          archetype: ArchetypeKind.value,
          fields: [_field('name', 'String')],
        ),
      );

      expect(context.fields.single.typeParameters, isEmpty);
    });
  });
}
