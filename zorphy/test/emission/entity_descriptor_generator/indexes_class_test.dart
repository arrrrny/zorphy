// Paired test for
// zorphy/lib/src/emission/entity_descriptor_generator/indexes_class.dart:
// <Entity>Indexes component descriptors, including nested @ZorphyValue paths.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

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
  fields: const [ZorphyFieldIr(name: 'id', type: 'String')],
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
          ZorphyIndexIr(fields: ['current.observedAtMillis']),
        ]),
      );
      expect(emitted, contains("name: 'current.observedAtMillis',"));
      expect(emitted, contains("pointer: '/current/observedAtMillis',"));
      expect(emitted, contains('entity.current.observedAtMillis;'));
      expect(emitted, contains('currentObservedAtMillis ='));
    },
  );
}
