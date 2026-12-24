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

ZorphyNodeIr _node2({
  List<ZorphyNodeIr> superTypes = const [],
  int schemaVersion = 1,
}) => ZorphyNodeIr(
  className: r'$Record',
  cleanName: 'Record',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: superTypes,
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'record',
  principalKeyFields: const [],
  schemaVersion: schemaVersion,
);

String _emitNode(
  ZorphyNodeIr node,
  List<BoundaryField> fields, {
  BoundaryCodecEmitter emitter = const BoundaryCodecEmitter(),
}) => ZorphyEmitter().emitSpecs([
  emitter.toWire(node, {r'$Record': fields}),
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

  test('a node with supertypes stamps its discriminator tag (#1303)', () {
    final code = _emitNode(_node2(superTypes: [_node()]), const []);
    expect(code, contains("'kind': 'record'"));
  });

  test('a maxDepth bound emits the recursion guard (#1303)', () {
    final code = _emitNode(_node(), const [
      BoundaryField(name: 'id', type: 'int'),
    ], emitter: const BoundaryCodecEmitter(maxDepth: 5));
    expect(code, contains('max_depth_exceeded'));
    expect(code, contains('depth > maxDepth'));
  });

  test('wireExpression binds a nullable local and guards null (#1303)', () {
    final expr = const BoundaryCodecEmitter().wireExpression(
      const BoundaryField(name: 'note', type: 'String?'),
    );
    expect(expr, contains('_note == null ? null :'));
  });

  test(
    'a declared schemaVersion field owns the key, no envelope stamp (#1303)',
    () {
      final code = _emitNode(_node2(schemaVersion: 2), const [
        BoundaryField(name: 'schemaVersion', type: 'int'),
      ]);
      expect(code, isNot(contains("map['schemaVersion'] = 2;")));
    },
  );

  test('schemaVersion above 1 without a declared field stamps the envelope (#1303)', () {
    final code = _emitNode(_node2(schemaVersion: 2), const [
      BoundaryField(name: 'id', type: 'int'),
    ]);
    expect(code, contains("map['schemaVersion'] = 2;"));
  });
}
