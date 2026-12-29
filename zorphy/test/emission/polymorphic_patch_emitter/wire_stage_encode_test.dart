// Paired test for
// lib/src/emission/polymorphic_patch_emitter/wire_stage_encode.dart
// (AGENTS.md rule 9) — the wire ENCODE expressions.
//
// Covers #1451 item 5: a `Set` field encodes through a sorted, deduped path
// (the encode stage sorts before emitting), so the wire value is order-stable.

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

const _emitter = PolymorphicPatchEmitter();

NameTypeClassComment _field(String name, String type) =>
    NameTypeClassComment(name, type, '');

List<NameTypeClassComment> _fields() => [
      _field('id', 'String'),
      _field('tags', 'Set<String>'),
      _field('tier', 'ProbeTier'),
    ];

/// Collapses formatting whitespace (line wrapping) so an assertion pins the
/// TOKENS the emitter chooses rather than the shape `dart_style` happens to
/// produce for a long line.
String _tokens(String source) => source.replaceAll(RegExp(r'\s+'), ' ');

void main() {
  group('wire encode: a Set field is sorted before emission (#1451 item 5)', () {
    test('the toWire for a Set<String> field sorts the elements', () {
      final source = _emitter.emitStandalone(
        name: 'Product',
        fields: _fields(),
        pointerConstNames: const {'id': 'idPointer'},
      );
      final tokens = _tokens(source);

      // The encode must not emit a bare unordered Set literal; it sorts the
      // elements so the wire value is deterministic.
      expect(tokens, contains('Set<String>'));
      expect(tokens, contains('.sort()'));
      // And it is reachable through toWire (the encode entry point).
      expect(tokens, contains('toWire'));
    });
  });

  group('wire encode: enum fields keep their decode/encode pair', () {
    test('an enum field round-trips through the wire stage', () {
      final source = _emitter.emitStandalone(
        name: 'Product',
        fields: [_field('id', 'String'), _field('tier', 'ProbeTier')],
        pointerConstNames: const {'id': 'idPointer'},
      );
      final tokens = _tokens(source);
      expect(tokens, contains('ProbeTier'));
      // The enum is encoded as its wire name and decoded from it.
      expect(tokens, contains('toWire'));
      expect(tokens, contains('fromWire'));
    });
  });
}
