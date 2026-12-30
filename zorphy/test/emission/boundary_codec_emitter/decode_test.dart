// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/decode.dart:
// `unknownEnumValue` lowers into the generated enum decode expression.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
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
);

String _emit(List<BoundaryField> fields) => ZorphyEmitter().emitSpecs([
  const BoundaryCodecEmitter().fromWire(_node(), {r'$Record': fields}),
]);

void main() {
  test('an enum without unknownEnumValue keeps the plain decode call', () {
    final code = _emit(const [
      BoundaryField(name: 'tier', type: 'ProbeTier', isEnum: true),
    ]);
    expect(
      code,
      contains(
        'ZorphyPatchWire.enumByName<ProbeTier>('
        'ProbeTier.values, raw_tier, \'/tier\', violations)',
      ),
    );
    expect(code, isNot(contains('unknownValue:')));
  });

  test('unknownEnumValue passes the fallback and mode into the decoder', () {
    final code = _emit(const [
      BoundaryField(
        name: 'tier',
        type: 'ProbeTier',
        isEnum: true,
        unknownEnumValue: 'ProbeTier.unknown',
      ),
    ]);
    expect(code, contains('unknownValue: ProbeTier.unknown'));
    expect(code, contains('mode: mode'));
  });

  test(
    'a Map<KeyEnum, ValueEnum> sends the fallback only to its enum type',
    () {
      final code = _emit(const [
        BoundaryField(
          name: 'statuses',
          type: 'Map<KeyEnum, ValueEnum>',
          enumElementTypes: {'KeyEnum', 'ValueEnum'},
          unknownEnumValue: 'ValueEnum.unknown',
        ),
      ]);
      final tokens = code.replaceAll(RegExp(r'\s+'), ' ');
      // The value reader is ValueEnum, so it receives the fallback.
      expect(tokens, contains('ValueEnum.values,'));
      expect(
        tokens,
        contains(
          'ZorphyPatchWire.enumByName<KeyEnum>(KeyEnum.values, entry.key, '
          'path_statuses, violations, unknownValue: null, mode: mode)',
        ),
      );
      expect('unknownValue: ValueEnum.unknown'.allMatches(tokens).length, 1);
    },
  );

  test('a prefixed enum field matches its qualified fallback identity', () {
    final code = _emit(const [
      BoundaryField(
        name: 'tier',
        type: 'p.Tier',
        isEnum: true,
        unknownEnumValue: 'p.Tier.unknown',
      ),
    ]);
    expect(code, contains('ZorphyPatchWire.enumByName<p.Tier>('));
    expect(code, contains('unknownValue: p.Tier.unknown'));
  });

  test(
    'a Map of a local and a prefixed same-named enum sends the fallback only '
    'to the prefixed enum',
    () {
      final code = _emit(const [
        BoundaryField(
          name: 'tiers',
          type: 'Map<Tier, p.Tier>',
          enumElementTypes: {'Tier', 'p.Tier'},
          unknownEnumValue: 'p.Tier.unknown',
        ),
      ]);
      final tokens = code.replaceAll(RegExp(r'\s+'), ' ');
      // The local Tier key must NOT receive p.Tier.unknown — it is not
      // assignable to Tier? and makes the generated code fail to compile.
      expect(
        tokens,
        contains(
          'ZorphyPatchWire.enumByName<Tier>(Tier.values, entry.key, '
          'path_tiers, violations, unknownValue: null, mode: mode)',
        ),
      );
      // Only the p.Tier value reader gets its own fallback.
      expect('unknownValue: p.Tier.unknown'.allMatches(tokens).length, 1);
    },
  );
}
