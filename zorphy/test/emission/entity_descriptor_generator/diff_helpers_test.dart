// Paired test for
// zorphy/lib/src/emission/entity_descriptor_generator/diff_helpers.dart: the
// writable/index rebuild dispatch — local-leaf arms, the computed-member no-op
// (#1391), and the foreign-leaf refusal when no local arm remains.
//
// Review finding on arrrrny/zorphy#1702: diff_helpers.dart was modified with no
// paired test (still grandfathered in test-pairing-baseline.txt), and the
// `leaves.isEmpty` early return returned `entity` before the foreign-leaf
// check, silently dropping the write for an uncovered foreign leaf.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_descriptor_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyUserMemberIr _computedGetter(String name) => ZorphyUserMemberIr(
  name: name,
  isFactory: false,
  returnType: 'int?',
  typeParameters: const [],
  parameters: const [],
  bodySource: '0',
  bodyIsLambda: true,
);

ZorphyNodeIr _node(
  String className, {
  String? qualifiedName,
  bool concreteLeaf = true,
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyUserMemberIr> computedGetters = const [],
  List<String> principalKeyFields = const ['id'],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: qualifiedName ?? 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: ArchetypeKind.entity,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: principalKeyFields,
  fields: fields,
  computedGetters: computedGetters,
  typeParameters: const [],
  isUnion: false,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

/// Renders the descriptor classes, scoping the emission to [localQualNames]
/// (the qualified names in the emitted library; null = every leaf is local).
String _render(PolymorphicIr ir, {Set<String>? localQualNames}) =>
    ZorphyEmitter().emitSpecs(
      EntityDescriptorGenerator(
        ir,
        localQualNames: localQualNames,
      ).descriptorClasses(),
    );

const _refusal = 'refusing to return it unchanged';

void main() {
  group('diff_helpers._rebuild dispatch', () {
    test('a computed local leaf is a no-op, not a foreign refusal (#1391)', () {
      // Sole field `score`; the only local leaf COMPUTES it, so there are no
      // local arms. With no foreign leaf this must be a plain no-op — not a
      // refusal (a computed getter is not a foreign leaf).
      final root0 = _node(
        r'$Shape',
        concreteLeaf: false,
        fields: [_fld('score', 'int')],
        principalKeyFields: const ['score'],
      );
      final computedLeaf = _node(
        r'$Computed',
        superTypes: [root0],
        computedGetters: [_computedGetter('score')],
      );
      final root = root0.copyWith(
        directSubTypes: [computedLeaf],
        allConcreteLeaves: [computedLeaf],
      );
      final code = _render(_ir([root, computedLeaf]));
      expect(
        code,
        isNot(contains(_refusal)),
        reason: 'a computed local leaf must not trigger the foreign refusal',
      );
    });

    test('regression: a foreign leaf storing the field refuses when all local leaves compute it', () {
      // All LOCAL leaves compute `score` (no local arms) and a FOREIGN leaf
      // stores it. The rebuild must refuse instead of silently returning
      // `entity` and dropping the write (the leaves.isEmpty early return).
      final root0 = _node(
        r'$Shape',
        concreteLeaf: false,
        fields: [_fld('score', 'int')],
        principalKeyFields: const ['score'],
      );
      final localComputed = _node(
        r'$Local',
        superTypes: [root0],
        computedGetters: [_computedGetter('score')],
      );
      final foreign = _node(
        r'$Foreign',
        qualifiedName: 'other.dart#Foreign',
        superTypes: [root0],
        fields: [_fld('score', 'int')],
      );
      final root = root0.copyWith(
        directSubTypes: [localComputed, foreign],
        allConcreteLeaves: [localComputed, foreign],
      );
      final code = _render(
        _ir([root, localComputed, foreign]),
        localQualNames: {root0.qualifiedName, localComputed.qualifiedName},
      );
      expect(
        code,
        contains(_refusal),
        reason:
            'a foreign uncovered leaf with no local arms must refuse, '
            'not return entity',
      );
    });

    test('stored local leaves get arms and no refusal', () {
      final root0 = _node(
        r'$Shape',
        concreteLeaf: false,
        fields: [_fld('score', 'int')],
        principalKeyFields: const ['score'],
      );
      final storeLeaf = _node(
        r'$Store',
        superTypes: [root0],
        fields: [_fld('score', 'int')],
      );
      final root = root0.copyWith(
        directSubTypes: [storeLeaf],
        allConcreteLeaves: [storeLeaf],
      );
      final code = _render(_ir([root, storeLeaf]));
      expect(
        code,
        contains('copyWith(score'),
        reason: 'a stored local leaf gets a copyWith arm',
      );
      expect(code, isNot(contains(_refusal)));
    });
  });
}
