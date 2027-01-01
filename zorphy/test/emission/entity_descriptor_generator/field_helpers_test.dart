// Paired test for
// zorphy/lib/src/emission/entity_descriptor_generator/field_helpers.dart: the
// visible-payload walk (own fields first, ancestors after, first declaration of
// a name winning) and the static descriptor member's name allocation.
//
// Review finding on arrrrny/zorphy#1168: a changed generator part must carry
// its mirrored asserting test (AGENTS.md §3.9), and the combined descriptor
// test is not a substitute for the pair.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_descriptor_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyUserMemberIr _getter(String name) => ZorphyUserMemberIr(
  name: name,
  isFactory: false,
  returnType: 'String?',
  typeParameters: const [],
  parameters: const [],
  bodySource: 'null',
  bodyIsLambda: true,
);

/// A forwarded user member (a static method / body constructor) — the same IR
/// shape as a computed getter but declared by the user, not computed.
ZorphyUserMemberIr _userMember(String name) => ZorphyUserMemberIr(
  name: name,
  isFactory: false,
  returnType: 'int?',
  typeParameters: const [],
  parameters: const [],
  bodySource: '0',
  bodyIsLambda: false,
);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyUserMemberIr> computedGetters = const [],
  List<ZorphyUserMemberIr> userMembers = const [],
  List<ZorphyVariantFactoryIr> variantFactories = const [],
  bool isUnion = false,
  bool concreteLeaf = true,
  List<String> principalKeyFields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: superTypes,
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: principalKeyFields,
  fields: fields,
  computedGetters: computedGetters,
  userMembers: userMembers,
  variantFactories: variantFactories,
  isUnion: isUnion,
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

/// Renders a single registry [Field] as a class-body member, strict.
String _renderRegistryField(Field field) => ZorphyEmitter().emitSpecs([
  Class((c) {
    c.name = '_Probe';
    c.fields.add(field);
  }),
], strict: true);

void main() {
  group('EntityDescriptorGenerator._visibleFields', () {
    test('own fields come first, then each ancestor\'s', () {
      // A value hierarchy admits supertypes (an entity leaf never does).
      final root = _node(
        r'$Base',
        archetype: ArchetypeKind.value,
        fields: [_fld('rootOnly', 'int')],
      );
      final leaf = _node(
        r'$Child',
        archetype: ArchetypeKind.value,
        superTypes: [root],
        fields: [_fld('leafOnly', 'String')],
      );
      final code = _render(_ir([leaf]));
      expect(code, contains("'leafOnly'"));
      expect(code, contains("'rootOnly'"));
      expect(
        code.indexOf("'leafOnly'"),
        lessThan(code.indexOf("'rootOnly'")),
        reason: 'the leaf declaration wins the order',
      );
    });

    test('a covariant redeclaration keeps the leaf\'s narrowed type', () {
      final root = _node(
        r'$Base',
        archetype: ArchetypeKind.value,
        fields: [_fld('payload', 'Object')],
      );
      final leaf = _node(
        r'$Child',
        archetype: ArchetypeKind.value,
        superTypes: [root],
        fields: [_fld('payload', 'String')],
      );
      final code = _render(_ir([leaf]));
      expect(code, contains('value as String'));
      expect(code, isNot(contains('value as Object')));
    });

    test('a computed getter is not a visible field', () {
      final node = _node(
        r'$Doc',
        fields: [_fld('documentId', 'String'), _fld('title', 'String')],
        computedGetters: [_getter('documentId')],
        principalKeyFields: const ['title'],
      );
      final code = _render(_ir([node]));
      expect(code, contains("'title'"));
      expect(code, isNot(contains("'documentId'")));
    });

    test('an ancestor\'s stored field is hidden by a computed getter', () {
      final root = _node(r'$Base', fields: [_fld('documentId', 'String')]);
      final leaf = _node(
        r'$Child',
        superTypes: [root],
        computedGetters: [_getter('documentId')],
        principalKeyFields: const ['documentId'],
      );
      expect(_render(_ir([leaf])), isNot(contains("'documentId'")));
    });

    test('a nullable field keeps its question mark in the write cast', () {
      final node = _node(
        r'$Doc',
        fields: [_fld('nickname', 'String', nullable: true)],
        principalKeyFields: const ['nickname'],
      );
      expect(_render(_ir([node])), contains('value as String?'));
    });
  });

  group('EntityDescriptorGenerator._descriptorFieldName', () {
    test('a free name stays `descriptor`', () {
      final node = _node(
        r'$Product',
        fields: [_fld('id', 'String')],
        principalKeyFields: const ['id'],
      );
      expect(
        _renderRegistryField(_fields(_ir([node]))[r'$Product']!),
        contains('descriptor ='),
      );
    });

    test('an entity field named descriptor moves it to entityDescriptor', () {
      final node = _node(
        r'$Product',
        fields: [_fld('id', 'String'), _fld('descriptor', 'int')],
        principalKeyFields: const ['id'],
      );
      expect(
        _renderRegistryField(_fields(_ir([node]))[r'$Product']!),
        contains('entityDescriptor ='),
      );
    });

    test('a value field named descriptor moves it to valueDescriptor', () {
      final node = _node(
        r'$Input',
        archetype: ArchetypeKind.value,
        fields: [_fld('descriptor', 'int')],
      );
      expect(
        _renderRegistryField(_fields(_ir([node]))[r'$Input']!),
        contains('valueDescriptor ='),
      );
    });

    test('a computed getter named descriptor counts as taken (#972)', () {
      final node = _node(
        r'$Doc',
        fields: [_fld('id', 'String')],
        computedGetters: [_getter('descriptor')],
        principalKeyFields: const ['id'],
      );
      expect(
        _renderRegistryField(_fields(_ir([node]))[r'$Doc']!),
        contains('entityDescriptor ='),
      );
    });

    test('all three candidates occupied emits nothing', () {
      final node = _node(
        r'$Product',
        fields: [
          _fld('id', 'String'),
          _fld('descriptor', 'int'),
          _fld('entityDescriptor', 'int'),
          _fld(r'$$descriptor', 'int'),
        ],
        principalKeyFields: const ['id'],
      );
      expect(_fields(_ir([node])), isEmpty);
      expect(_render(_ir([node])), isNot(contains('_ProductDescriptor')));
    });

    test(
      'a forwarded user member named descriptor counts as taken (#1702)',
      () {
        final node = _node(
          r'$Doc',
          fields: [_fld('id', 'String')],
          principalKeyFields: const ['id'],
          userMembers: [_userMember('descriptor')],
        );
        expect(
          _renderRegistryField(_fields(_ir([node]))[r'$Doc']!),
          contains('entityDescriptor ='),
          reason:
              'a forwarded member named descriptor must occupy the name, '
              'so the static descriptor field moves to entityDescriptor',
        );
      },
    );

    test('a variant factory named valueDescriptor counts as taken (#1702)', () {
      // A union root (`value` archetype) carries a variant factory named after
      // its descriptor field; the factory must occupy that name so the static
      // descriptor field is renamed away from it.
      final node = _node(
        r'$Doc',
        archetype: ArchetypeKind.value,
        isUnion: true,
        concreteLeaf: false,
        fields: [_fld('id', 'String')],
        principalKeyFields: const ['id'],
        variantFactories: [
          ZorphyVariantFactoryIr(
            name: 'valueDescriptor',
            variantClassName: r'$DocThing',
          ),
        ],
      );
      expect(
        _fields(_ir([node]))[r'$Doc']!.name,
        isNot('valueDescriptor'),
        reason:
            'a variant factory named valueDescriptor must occupy the '
            'descriptor field name, so the static field is renamed',
      );
    });
  });
}
