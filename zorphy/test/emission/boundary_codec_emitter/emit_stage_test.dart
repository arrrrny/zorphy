// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/emit_stage.dart (AGENTS.md
// §3.9). Fast fixtures via BoundaryCodecEmitter.fromWire (no analyzer — the
// full survey of this file hangs on a looping mutant, so the pinned
// expressions are asserted directly).
//
// Each test pins one branch a builtin mutation flips:
//  * L73 number.negative — the fromWire maxDepth default must stay 64;
//  * L104 and/op.eq/op.neq — the
//    `upcaster != null && node.migrateWireName == null` gate on the optional
//    migrateWire parameter: a plain node must NOT emit it (the || mutant
//    adds it, the == mutant inverts the gate and adds it);
//  * L235 and/and_chain — the abstractRoot
//    `isUnion && isSealedRoot && !isConcreteLeaf` gate: a union root that is
//    a concrete leaf emits a concrete body, not an abstract declaration (the
//    || mutant treats it as abstract).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  String className = r'$Product',
  bool isUnion = false,
  bool isSealedRoot = true,
  bool isConcreteLeaf = true,
  Map<String, Object?> Function(Map<String, Object?> raw, int fromVersion)?
  migrateWire,
  String? migrateWireName,
}) => ZorphyNodeIr(
  className: className,
  cleanName: className.replaceAll(r'$', ''),
  archetype: ArchetypeKind.entity,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: false,
  isConcreteLeaf: isConcreteLeaf,
  isUnion: isUnion,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: className.replaceAll(r'$', ''),
  principalKeyFields: const ['id'],
  fields: const [],
  replaySafe: null,
  isSyntheticLeaf: false,
  migrateWire: migrateWire,
  migrateWireName: migrateWireName,
);

String _emitFromWire(ZorphyNodeIr node) => ZorphyEmitter().emitSpecs([
  const BoundaryCodecEmitter().fromWire(node, {node.cleanName: []}),
]);

String _emitToWire(ZorphyNodeIr node) => ZorphyEmitter().emitSpecs([
  const BoundaryCodecEmitter().toWire(node, {node.cleanName: []}),
]);

bool _has(String src, String needle) =>
    src.replaceAll(RegExp(r'\s+'), ' ').contains(needle);

void main() {
  group('fromWire emit_stage edges (#1303)', () {
    test('fromWire defaults maxDepth to 64 (L73)', () {
      final src = _emitFromWire(_node());
      // the number.negative mutant (-64) changes this default
      expect(_has(src, 'int maxDepth = 64'), isTrue);
    });

    test('a plain node emits no migrateWire parameter (L104)', () {
      final src = _emitFromWire(_node());
      // the || mutant adds it (false || true), the == mutant inverts the gate
      // and adds it; both wrongly declare the optional upcaster parameter
      expect(_has(src, 'migrateWire'), isFalse);
    });

    test('a migrateWire upcaster (no name) adds the typed migrateWire param (L104)', () {
      final src = _emitFromWire(_node(migrateWire: (raw, fromVersion) => raw));
      // the op.eq mutant on `migrateWireName == null` omits the parameter; pin
      // the typed parameter in the signature, not just the bare name (the body
      // can reference migrateWire even when the parameter is absent)
      expect(_has(src, 'int fromVersion)? migrateWire'), isTrue);
    });

    test('a union root that is a concrete leaf emits a concrete body, not an '
        'abstract declaration (L235)', () {
      final src = _emitFromWire(
        _node(isUnion: true, isSealedRoot: true, isConcreteLeaf: true),
      );
      // correct abstractRoot = false (concrete leaf) -> concrete body; the ||
      // mutant treats it as abstract and emits a bodiless declaration. The
      // concrete body carries the violations initializer; the abstract form
      // does not.
      expect(_has(src, 'if (depth > maxDepth)'), isTrue);
      expect(_has(src, 'final violations'), isTrue);
      expect(src, isNot(contains('abstract')));
    });

    test('a union root that is a concrete leaf toWires a concrete body (L235)', () {
      final src = _emitToWire(
        _node(isUnion: true, isSealedRoot: true, isConcreteLeaf: true),
      );
      // toWire's abstractRoot gate is the same && chain; the || mutant marks a
      // union concrete-leaf abstract and emits a bodiless declaration, dropping
      // the concrete map body. Correct keeps the body.
      expect(_has(src, 'final map'), isTrue);
      expect(_has(src, 'return map'), isTrue);
      expect(src, isNot(contains('abstract')));
    });

    test(
      'abstractRoot stays concrete across operand combinations (L235 chain)',
      () {
        // exercise the && chain with the middle/first operands flipped: every
        // combo keeps isConcreteLeaf true, so the gate stays false and the body
        // is emitted — this pins the negation and a || insertion in the chain
        // (a reassociation alone cannot change the observable)
        for (final combo in [
          (isUnion: true, isSealedRoot: true, isConcreteLeaf: true),
          (isUnion: true, isSealedRoot: false, isConcreteLeaf: true),
          (isUnion: false, isSealedRoot: true, isConcreteLeaf: true),
          (isUnion: false, isSealedRoot: false, isConcreteLeaf: true),
        ]) {
          final src = _emitToWire(
            _node(
              isUnion: combo.isUnion,
              isSealedRoot: combo.isSealedRoot,
              isConcreteLeaf: combo.isConcreteLeaf,
            ),
          );
          // not a fully-abstract root (only all-three-true-negated is abstract)
          expect(_has(src, 'final map'), isTrue, reason: 'combo $combo');
        }
      },
    );
  });
}
