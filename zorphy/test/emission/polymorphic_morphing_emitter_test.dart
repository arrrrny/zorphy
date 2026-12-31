// Paired pure-unit test for lib/src/emission/polymorphic_morphing_emitter.dart.
//
// Pins the morphing extensions the emitter produces: one `<Source>Morphing`
// extension per source leaf with a `changeTo<Target>` (via `fromTrusted`) for
// every other leaf, fields mapped by name with the shared non-nullable fields
// copied verbatim, the fail-closed refusal when the hierarchy has fewer than
// two leaves (no sibling to become), and the #1447 exclusion of a foreign
// morph target while local siblings still morph.
//
// Built from hand-made IR (no analyzer, no temp fixture, no build_runner) so
// the emission is deterministic and pure — the whole point of keeping this file
// in the mutation ladder's fast phase (issue #1441).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emitter.dart';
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

ZorphyNodeIr _unionRoot(
  String className,
  List<ZorphyNodeIr> leaves, {
  List<String> typeParameters = const [],
}) => ZorphyNodeIr(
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
  typeParameters: typeParameters,
  isUnion: true,
);

PolymorphicField _f(String name, String type) =>
    PolymorphicField(name: name, type: type);

void main() {
  group('PolymorphicMorphingEmitter (#1441 paired pure-unit)', () {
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

    test('a foreign morph target is excluded while local siblings still morph '
        '(#1447)', () {
      // File-qualified node shape (the exclusion logic keys on the qualified
      // name and the synthetic-leaf flags), as the clean-master pair used.
      ZorphyNodeIr leaf(String qn, String clean) => ZorphyNodeIr(
        className: '\$$clean',
        qualifiedName: qn,
        cleanName: clean,
        archetype: ArchetypeKind.value,
        isSealedRoot: false,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'kind',
        discriminatorValue: clean.toLowerCase(),
        isUnion: true,
        isSyntheticLeaf: true,
      );

      final localA = leaf(r'alpha.dart#$LocalA', 'LocalA');
      final localB = leaf(r'alpha.dart#$LocalB', 'LocalB');
      final foreign = leaf(r'beta.dart#$ForeignC', 'ForeignC');
      final root = ZorphyNodeIr(
        className: r'$Root',
        qualifiedName: r'alpha.dart#$Root',
        cleanName: 'Root',
        archetype: ArchetypeKind.value,
        isSealedRoot: true,
        isAbstractIntermediate: false,
        isConcreteLeaf: false,
        superTypes: const [],
        directSubTypes: [localA, localB, foreign],
        allConcreteLeaves: [localA, localB, foreign],
        discriminatorKey: 'kind',
        discriminatorValue: 'root',
        isUnion: true,
      );
      final ir = PolymorphicIr(
        nodes: {
          root.qualifiedName: root,
          localA.qualifiedName: localA,
          localB.qualifiedName: localB,
          foreign.qualifiedName: foreign,
        },
        roots: [root],
        diagnostics: const [],
      );
      final scoped = PolymorphicMorphingEmitter.withEmitter(
        ZorphyEmitter(),
        localQualNames: {
          r'alpha.dart#$Root',
          r'alpha.dart#$LocalA',
          r'alpha.dart#$LocalB',
        },
        classIr: ir,
      );
      final out = scoped.emit(root: root, fields: const {});

      // The two local leaves morph into each other ...
      expect(out, contains('changeToLocalB'));
      expect(out, contains('changeToLocalA'));
      // ... but the foreign leaf is neither a source nor a target.
      expect(out, isNot(contains('ForeignC')));
      expect(out, isNot(contains('changeToForeignC')));
    });
  });
}
