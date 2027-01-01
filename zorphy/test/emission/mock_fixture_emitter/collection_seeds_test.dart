// Paired test for lib/src/emission/mock_fixture_emitter/collection_seeds.dart:
// `_samplePatch` builds a `<Clean>Patch` by applying one fluent `with<Field>`
// call per seedable field and returns the patch. The single-return tail is
// emitted as `refer('patch').returned.statement` (the #1580 typed-AST idiom,
// byte-identical to the former `const Code('return patch;')`), so the emitted
// builder must still end by returning the patch.
//
// A dispatch node returns a LEAF's patch rather than its own (a sealed root
// patch is implicitly abstract), via the leaf's `MockData.samplePatch()`.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/mock_fixture_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  required String className,
  required ArchetypeKind archetype,
  List<ZorphyNodeIr> children = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
      className: className,
      cleanName: className.replaceAll(r'$', ''),
      archetype: archetype,
      isSealedRoot: false,
      isAbstractIntermediate: false,
      isConcreteLeaf: children.isEmpty,
      superTypes: const [],
      directSubTypes: children,
      allConcreteLeaves: const [],
      discriminatorKey: '',
      discriminatorValue: '',
      principalKeyFields: const [],
      replaySafe: false,
      isSyntheticLeaf: false,
      fields: fields,
    );

void main() {
  group('collection_seeds _samplePatch()', () {
    test('a fielded entity samplePatch applies each field and returns the patch',
        () {
      final emitted = MockFixtureEmitter().emitForNode(
        _node(
          className: r'$NamedEntity',
          archetype: ArchetypeKind.entity,
          fields: const [
            ZorphyFieldIr(name: 'name', type: 'String'),
            ZorphyFieldIr(name: 'tags', type: 'List<String>'),
          ],
        ),
      );

      // The patch is accumulated through fluent per-field setters ...
      expect(emitted, contains('patch = patch.with'));
      // ... and the builder returns the patch (the changed single-return tail).
      expect(emitted, contains('return patch;'));
    });

    test('a dispatch entity samplePatch delegates to a leaf samplePatch', () {
      final emitted = MockFixtureEmitter().emitForNode(
        _node(
          className: r'$RootEntity',
          archetype: ArchetypeKind.entity,
          children: [
            _node(className: r'$LeafEntityA', archetype: ArchetypeKind.entity),
            _node(className: r'$LeafEntityB', archetype: ArchetypeKind.entity),
          ],
        ),
      );

      // The dispatch root cannot instantiate its own patch; it returns the
      // first concrete leaf's seeded patch instead.
      expect(emitted, contains('MockData.samplePatch();'));
      expect(emitted, isNot(contains('var patch = RootEntityPatch();')));
    });
  });
}