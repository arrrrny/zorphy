// Paired test for
// zorphy/lib/src/emission/entity_descriptor_generator/indexes_class.dart:
// <Entity>Indexes component descriptors, including nested @ZorphyValue paths.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyIndexPathSegment _segment(
  String name,
  String type, {
  bool nullable = false,
}) => ZorphyIndexPathSegment(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(List<ZorphyIndexIr> indexes) => ZorphyNodeIr(
  className: r'$Listing',
  cleanName: 'Listing',
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'listing',
  principalKeyFields: const ['id'],
  indexes: indexes,
  fields: const [
    ZorphyFieldIr(name: 'id', type: 'String'),
    ZorphyFieldIr(name: 'current', type: r'$PriceCurrent'),
    ZorphyFieldIr(name: 'maybe', type: r'$PriceCurrent', isNullable: true),
  ],
);

String _compose(ZorphyNodeIr node) => const ArchetypeComposer().compose(
  PolymorphicIr(
    nodes: {node.className: node},
    roots: [node],
    diagnostics: const [],
  ),
);

void main() {
  test('a top-level component keeps its /field pointer', () {
    final emitted = _compose(
      _node(const [
        ZorphyIndexIr(fields: ['id']),
      ]),
    );
    expect(emitted, contains("pointer: '/id'"));
    expect(emitted, contains('=> entity.id;'));
  });

  test(
    'a nested path component emits an RFC 6901 pointer and getter chain',
    () {
      final emitted = _compose(
        _node(const [
          ZorphyIndexIr(
            fields: ['current.observedAtMillis'],
            pathSegments: {
              'current.observedAtMillis': [
                ZorphyIndexPathSegment(
                  name: 'current',
                  type: r'$PriceCurrent',
                  isNullable: false,
                ),
                ZorphyIndexPathSegment(
                  name: 'observedAtMillis',
                  type: 'int',
                  isNullable: false,
                ),
              ],
            },
          ),
        ]),
      );
      expect(emitted, contains("name: 'current.observedAtMillis',"));
      expect(emitted, contains("pointer: '/current/observedAtMillis',"));
      expect(emitted, contains('entity.current.observedAtMillis;'));
      expect(emitted, contains('currentObservedAtMillis ='));
    },
  );

  test('a nested write rebuilds the chain instead of returning the entity', () {
    final emitted = _compose(
      _node([
        ZorphyIndexIr(
          fields: const ['current.observedAtMillis'],
          pathSegments: {
            'current.observedAtMillis': [
              _segment('current', r'$PriceCurrent'),
              _segment('observedAtMillis', 'int'),
            ],
          },
        ),
      ]),
    );
    expect(emitted, contains('static Listing _setCurrentObservedAtMillis'));
    expect(
      emitted,
      contains(
        'current: entity.current.copyWith(observedAtMillis: value as int),',
      ),
    );
    expect(emitted, isNot(contains('(entity, value) => entity;')));
  });

  test('a nullable intermediate gets ?. on every hop and a guarded write', () {
    final emitted = _compose(
      _node([
        ZorphyIndexIr(
          fields: const ['maybe.observedAtMillis'],
          pathSegments: {
            'maybe.observedAtMillis': [
              _segment('maybe', r'$PriceCurrent', nullable: true),
              _segment('observedAtMillis', 'int'),
            ],
          },
        ),
      ]),
    );
    expect(emitted, contains('entity.maybe?.observedAtMillis;'));
    expect(emitted, contains('final _maybe = entity.maybe;'));
    expect(emitted, contains('if (_maybe == null) return entity;'));
    expect(
      emitted,
      contains('maybe: _maybe.copyWith(observedAtMillis: value as int),'),
    );
  });

  test('a nullable leaf keeps its ? in the narrowed cast', () {
    final emitted = _compose(
      _node([
        ZorphyIndexIr(
          fields: const ['current.note'],
          pathSegments: {
            'current.note': [
              _segment('current', r'$PriceCurrent'),
              _segment('note', 'String?', nullable: true),
            ],
          },
        ),
      ]),
    );
    expect(
      emitted,
      contains('current: entity.current.copyWith(note: value as String?),'),
    );
  });

  group('issue #1450 index emission fixes', () {
    test('a nested path on a computed-getter root emits a valid setter', () {
      // `current` is a computed getter, so the nested write bridge cannot
      // rebuild through copyWith; the generated setter must still be valid
      // code (a lambda returning the entity), never a bare `entity` body under
      // lambda=false (`{ entity }`).
      final node = ZorphyNodeIr(
        className: r'$Listing',
        qualifiedName: r'test.dart#$Listing',
        cleanName: 'Listing',
        archetype: ArchetypeKind.entity,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: 'listing',
        principalKeyFields: const ['id'],
        indexes: [
          ZorphyIndexIr(
            fields: const ['current.note'],
            pathSegments: const {
              'current.note': [
                ZorphyIndexPathSegment(
                  name: 'current',
                  type: r'$PriceCurrent',
                  isNullable: false,
                ),
                ZorphyIndexPathSegment(
                  name: 'note',
                  type: 'String',
                  isNullable: false,
                ),
              ],
            },
          ),
        ],
        fields: const [ZorphyFieldIr(name: 'id', type: 'String')],
        computedGetters: const [
          ZorphyUserMemberIr(
            name: 'current',
            isFactory: false,
            returnType: r'$PriceCurrent',
            typeParameters: const [],
            parameters: const [],
            bodySource: '',
            bodyIsLambda: false,
          ),
        ],
      );
      final emitted = _compose(node);
      expect(emitted, isNot(contains('{ entity }')));
    });

    test('an index component emits the field wire name (issue #1450)', () {
      final node = ZorphyNodeIr(
        className: r'$Listing',
        qualifiedName: r'test.dart#$Listing',
        cleanName: 'Listing',
        archetype: ArchetypeKind.entity,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: 'listing',
        principalKeyFields: const ['id'],
        indexes: const [
          ZorphyIndexIr(fields: ['sku']),
        ],
        fields: const [
          ZorphyFieldIr(name: 'id', type: 'String'),
          ZorphyFieldIr(name: 'sku', type: 'String', wireName: 'itemSku'),
        ],
      );
      final emitted = _compose(node);
      // Fix: the component's ZorphyField uses the field's wire name, not the
      // Dart name, for the wire key.
      expect(emitted, contains("jsonKey: 'itemSku'"));
      expect(emitted, contains("name: 'sku'"));
    });
  });
}
