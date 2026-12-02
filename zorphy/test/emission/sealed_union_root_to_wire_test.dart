// Regression tests for arrrrny/zorphy#560: a `sealed` union root whose every
// leaf overrides `toWire` must NOT carry a concrete dispatch `toWire` body.
//
// Dynamic dispatch on a sealed hierarchy always selects a leaf override, so the
// root's `final value = this; …` body is unreachable dead code. That dead body
// leaves an unkillable `maxDepth = 64` mutant at the root (the `64 -> -64`
// mutant survives every test, because the default can never be read). The fix
// emits an abstract `toWire` declaration (no body) on the sealed union root; the
// concrete leaves keep their fully-mutable `maxDepth = 64` bodies.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf(String className) {
  return ZorphyNodeIr(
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
    discriminatorValue: className.replaceAll(r'$', ''),
    principalKey: null,
    replaySafe: null,
    isSyntheticLeaf: false,
    typeParameters: const [],
  );
}

ZorphyNodeIr _sealedUnionRoot(List<ZorphyNodeIr> leaves) {
  return ZorphyNodeIr(
    className: r'$AppFailure',
    cleanName: 'AppFailure',
    archetype: ArchetypeKind.value,
    isSealedRoot: true,
    isAbstractIntermediate: false,
    isConcreteLeaf: false,
    superTypes: const [],
    directSubTypes: leaves,
    allConcreteLeaves: leaves,
    discriminatorKey: 'kind',
    discriminatorValue: '',
    principalKey: null,
    replaySafe: null,
    isSyntheticLeaf: false,
    typeParameters: const [],
    isUnion: true,
  );
}

String _emit(List<Method> methods) => ZorphyEmitter().emitSpecs(methods);

String _compact(String source) => source.replaceAll(RegExp(r'\s+'), '');

void main() {
  group('#560 sealed union root — no dead toWire body', () {
    late ZorphyNodeIr root;
    late Map<String, List<BoundaryField>> fields;

    setUp(() {
      root = _sealedUnionRoot([_leaf(r'$NetworkFailure'), _leaf(r'$Timeout')]);
      fields = <String, List<BoundaryField>>{};
    });

    test('the root toWire is abstract (no dispatch body)', () {
      final compact = _compact(
        _emit([
          const BoundaryCodecEmitter(
            maxDepth: 64,
          ).toWire(root, fields, maxDepth: 64),
        ]),
      );
      // No dead dispatch body survives on the root.
      expect(
        compact,
        isNot(contains('finalvalue=this;')),
        reason: 'the sealed union root must not emit a dead dispatch body',
      );
      // The declaration is abstract: it ends with `;` and carries no body.
      expect(
        compact,
        contains('Map<String,Object?>toWire({intdepth=0,intmaxDepth=64,});'),
        reason: 'the root toWire is an abstract declaration',
      );
    });

    test('a concrete leaf keeps its concrete toWire body', () {
      final leaf = root.directSubTypes.first;
      final compact = _compact(
        _emit([
          const BoundaryCodecEmitter(
            maxDepth: 64,
          ).toWire(leaf, fields, maxDepth: 64),
        ]),
      );
      expect(
        compact,
        isNot(contains('toWire({intdepth=0,intmaxDepth=64,});')),
        reason: 'a leaf toWire is concrete, never abstract',
      );
      expect(compact, contains('maxDepth=64'));
    });
  });
}
