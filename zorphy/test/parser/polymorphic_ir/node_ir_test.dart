// Paired test for zorphy/lib/src/parser/polymorphic_ir/node_ir.dart: the node
// record the resolver builds and the `copyWith` that rewires it. The
// named-constructor list (issue #1169) is the field this file pins, because a
// bare forward in `copyWith` would silently clear it on an unrelated update.

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  List<ZorphyNamedConstructorIr> namedConstructors = const [],
  List<ZorphyUserParamIr>? constConstructorParams,
}) => ZorphyNodeIr(
  className: r'$Config',
  cleanName: 'Config',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'config',
  namedConstructors: namedConstructors,
  constConstructorParams: constConstructorParams,
);

const _named = ZorphyNamedConstructorIr(
  name: 'mockFirst',
  isFactory: false,
  isConst: true,
  parameters: [],
  initializers: [],
  redirectTarget: null,
  documentation: [],
);

const _param = ZorphyUserParamIr(
  name: 'id',
  type: 'String',
  isNamed: true,
  isRequired: true,
  isOptionalPositional: false,
  defaultValue: null,
);

void main() {
  group('ZorphyNodeIr', () {
    test('named constructors default to an empty list', () {
      expect(_node().namedConstructors, isEmpty);
      expect(_node().constConstructorParams, isNull);
    });

    test('named constructors and the const parameter list are carried', () {
      final node = _node(
        namedConstructors: const [_named],
        constConstructorParams: const [_param],
      );

      expect(node.namedConstructors.single.name, 'mockFirst');
      expect(node.constConstructorParams!.single.name, 'id');
    });

    test('copyWith replaces the named-constructor list when asked', () {
      final node = _node(namedConstructors: const [_named]);
      final copied = node.copyWith(namedConstructors: const []);

      expect(copied.namedConstructors, isEmpty);
    });

    test('copyWith preserves the list on an unrelated update', () {
      final node = _node(namedConstructors: const [_named]);
      final copied = node.copyWith(isUnion: true);

      expect(copied.isUnion, isTrue);
      expect(copied.namedConstructors, same(node.namedConstructors));
      expect(copied.constConstructorParams, isNull);
    });

    test('copyWith preserves the const parameter list when not passed', () {
      final node = _node(constConstructorParams: const [_param]);
      final copied = node.copyWith(isUnion: true);

      expect(copied.constConstructorParams, same(node.constConstructorParams));
    });

    test('toString names the archetype, class and discriminator', () {
      expect(_node().toString(), r'value:Config(kind=config)');
    });
  });

  group('digest membership (zorphy#1273)', () {
    ZorphyFieldIr field({
      String name = 'target',
      bool ignored = false,
      bool includeInDigest = true,
    }) => ZorphyFieldIr(
      name: name,
      type: 'String',
      isIgnored: ignored,
      includeInDigest: includeInDigest,
    );

    test('no declared identity digests every eligible field', () {
      final node = _node();

      expect(node.identityFields, isEmpty);
      expect(node.digests(field()), isTrue);
      expect(node.digests(field(ignored: true)), isFalse);
      expect(node.digests(field(includeInDigest: false)), isFalse);
    });

    test('a declared identity narrows the digest to its names', () {
      final node = _node().copyWith(identityFields: const ['target']);

      expect(node.digests(field(name: 'target')), isTrue);
      expect(node.digests(field(name: 'requestSlots')), isFalse);
    });

    test('copyWith replaces the identity list and preserves it otherwise', () {
      final node = _node().copyWith(identityFields: const ['target']);

      expect(node.identityFields, ['target']);
      expect(node.copyWith(isUnion: true).identityFields, ['target']);
      expect(node.copyWith(identityFields: const []).identityFields, isEmpty);
    });
  });
}
