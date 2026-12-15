// Paired test for
// zorphy/lib/src/emission/archetype_composer/compose_stages.dart: the
// top-level name-collision guard and the sentinel decision.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  List<ZorphyFieldIr> fields = const [],
  String? intentName,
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
  intentName: intentName,
  replaySafe: archetype == ArchetypeKind.intent ? true : null,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

void main() {
  test('a non-intent leaf still guards its top-level CopyWith name', () {
    // The intent branch must not REPLACE the non-intent one: `$FooCopyWith`
    // beside `$Foo` would emit a duplicate `FooCopyWith` interface, so
    // generation refuses loudly. No intent is present, so only the
    // non-intent branch can catch it.
    final ir = _ir([_node(r'$Foo'), _node(r'$FooCopyWith')]);

    expect(
      () => const ArchetypeComposer().compose(ir),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('FooCopyWith'),
        ),
      ),
    );
  });

  test('an intent-only library declares the sentinel for a nullable field', () {
    final ir = _ir([
      _node(
        r'$NoteIntent',
        archetype: ArchetypeKind.intent,
        intentName: 'note',
        fields: [_fld('note', 'String', nullable: true)],
      ),
    ]);

    final out = const ArchetypeComposer().compose(ir);

    // No entity/value hierarchy exists to own the declaration.
    expect(
      out,
      contains('const Object _sentinel = _ZorphyCopyWithSentinel();'),
    );
  });
}
