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
}
