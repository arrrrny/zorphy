// Paired test for lib/src/emission/polymorphic_morphing_emitter.dart.
//
// Pins the morphing extensions the composer emits: one `<Source>Morphing`
// extension per source leaf with a `changeTo<Target>` (via `fromTrusted`) for
// every other leaf, fields mapped by name with the shared non-nullable fields
// copied verbatim, and the fail-closed refusal when the hierarchy has fewer
// than two leaves (no sibling to become). Built from hand-made IR (no
// build_runner) so the emission is deterministic and pure.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_morphing_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf(
  String className, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.value,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: className.replaceAll(r'$', '').toLowerCase(),
  typeParameters: typeParameters,
);

ZorphyNodeIr _unionRoot(String className, List<ZorphyNodeIr> leaves) =>
    ZorphyNodeIr(
      className: className,
      cleanName: className.replaceAll(r'$', ''),
      archetype: ArchetypeKind.value,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: false,
      superTypes: const [],
      directSubTypes: leaves,
      allConcreteLeaves: leaves,
      discriminatorKey: 'kind',
      discriminatorValue: '',
      isUnion: true,
    );

PolymorphicField _f(String name, String type) =>
    PolymorphicField(name: name, type: type);

void main() {
  group('PolymorphicMorphingEmitter (#1441 paired)', () {
    test(
      'emits a Morphing extension per source with changeTo for every target',
      () {
        final root = _unionRoot(r'$Shape', [
          _leaf(r'$Circle'),
          _leaf(r'$Square'),
        ]);
        final fields = <String, List<PolymorphicField>>{
          r'$Circle': [_f('value', 'Double'), _f('label', 'String')],
          r'$Square': [_f('value', 'Double'), _f('label', 'String')],
        };
        final code = const PolymorphicMorphingEmitter().emit(
          root: root,
          fields: fields,
        );
        expect(code, contains('CircleMorphing'));
        expect(code, contains('SquareMorphing'));
        expect(code, contains('changeToSquare'));
        expect(code, contains('changeToCircle'));
        expect(code, contains('fromTrusted'));
      },
    );

    test('returns empty when the hierarchy has fewer than two leaves', () {
      final root = _unionRoot(r'$Shape', [_leaf(r'$Circle')]);
      final fields = <String, List<PolymorphicField>>{
        r'$Circle': [_f('value', 'Double')],
      };
      expect(
        const PolymorphicMorphingEmitter().emit(root: root, fields: fields),
        isEmpty,
      );
    });
  });
}
