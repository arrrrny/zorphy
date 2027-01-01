// Paired test for lib/src/emission/mock_fixture_emitter/collection_seeds.dart:
// `_samplePatch` builds a `<X>Patch` and returns it.
//
// The #1727 change replaced `const Code('return patch;')` with the #1580 idiom
// `refer('patch').returned.statement`, which emits byte-identical
// `return patch;` (issue #1580 / precedent 5f0b3a8b). This pair asserts the
// observable contract — `samplePatch()` builds the patch and returns it — so
// the behavior-preserving move is covered by its own mirrored test (AGENTS.md
// §3.9) instead of staying grandfathered.
//
// samplePatch is emitted for concrete entities (an intent with only a String
// field emits the mock data but no samplePatch), so the pair targets an
// entity.

@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';
import 'package:zorphy/src/emission/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _entity({
  required String className,
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.entity,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: '',
  discriminatorValue: '',
  principalKeyFields: const [],
  replaySafe: false,
  isSyntheticLeaf: false,
  fields: fields,
);

void main() {
  group('MockCollectionSeeds samplePatch()', () {
    test('a concrete entity samplePatch builds and returns the patch', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _entity(
          className: r'$NamedEntity',
          fields: const [ZorphyFieldIr(name: 'name', type: 'String')],
        ),
      );

      expect(emitted, contains('samplePatch()'));
      expect(emitted, contains('var patch ='));
      // The changed line: the patch is returned by name (the #1580
      // `refer('patch').returned.statement` idiom, byte-identical to the old
      // `const Code('return patch;')`).
      expect(emitted, contains('return patch;'));
    });

    test('a multi-field entity samplePatch still returns the built patch', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _entity(
          className: r'$RichEntity',
          fields: const [
            ZorphyFieldIr(name: 'name', type: 'String'),
            ZorphyFieldIr(name: 'count', type: 'int'),
          ],
        ),
      );

      expect(emitted, contains('samplePatch()'));
      expect(emitted, contains('var patch ='));
      expect(emitted, contains('return patch;'));
    });
  });
}