// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/towire_body.dart:
// `includeIfNull` controls explicit-null keys on toWire (issue #1275).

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
  const BoundaryCodecEmitter().toWire(_node(), {r'$Record': fields}),
]);

void main() {
  test(
    'includeIfNull: false omits a null key even with a constructor default',
    () {
      final code = _emit(const [
        BoundaryField(
          name: 'note',
          type: 'String?',
          defaultValue: "'default'",
          includeIfNull: false,
        ),
      ]);
      expect(code, contains('if (_note != null)'));
      expect(code, isNot(contains("map['note'] = _note == null ? null")));
    },
  );

  test('includeIfNull: true writes an explicit null key', () {
    final code = _emit(const [
      BoundaryField(name: 'note', type: 'String?', includeIfNull: true),
    ]);
    expect(code, contains("map['note'] = _note == null ? null"));
  });

  test('with no override a defaulted nullable field writes its null', () {
    final code = _emit(const [
      BoundaryField(name: 'note', type: 'String?', defaultValue: "'default'"),
    ]);
    expect(code, contains("map['note'] = _note == null ? null"));
  });
}
