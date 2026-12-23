// Paired test for
// zorphy/lib/src/emission/archetype_composer/payload_helpers.dart:
// field metadata is forwarded into the BoundaryField payload.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node() => ZorphyNodeIr(
  className: r'$Record',
  cleanName: 'Record',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'record',
  principalKeyFields: const [],
  fields: const [
    ZorphyFieldIr(
      name: 'note',
      type: 'String?',
      isNullable: true,
      wireName: 'note_text',
      isIgnored: false,
      includeIfNull: false,
      unknownEnumValue: 'ProbeTier.unknown',
    ),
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
  test('@ZorphyField wire options reach the emitted boundary codec', () {
    final emitted = _compose(_node());
    expect(emitted, contains("if (_note != null)"));
    expect(emitted, contains("map['note_text'] = _note"));
  });
}
