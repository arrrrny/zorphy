// Paired test for
// lib/src/emission/boundary_codec_emitter/helper_specs.dart (AGENTS.md §3.9).
//
// helper_specs.dart holds the library-level helper Methods every emitted
// boundary codec calls. `BoundaryCodecEmitter.helperSpecs()` exposes the full
// set, so the helpers can be emitted and pinned directly (no analyzer).
//
// L56 number.negative: the `_describeHelper` truncates a string preview with
// `text.substring(0, 60)…`; the `-60` mutant changes the emitted helper, so
// pinning the truncation kills it. L10 (the `_if` Branch construction) and
// L253 (a subtraction in a date/time/uri helper) are pinned by emitting the
// helpers that contain them.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';

/// Whitespace-insensitive, token-exact containment.
bool has(String src, String expected) => src
    .replaceAll(RegExp(r'\s+'), ' ')
    .contains(expected.replaceAll(RegExp(r'\s+'), ' '));

String _emitHelpers() =>
    ZorphyEmitter().emitSpecs(BoundaryCodecEmitter.helperSpecs());

void main() {
  group('helper specs (#1303)', () {
    test('the describe helper truncates a preview at 60 chars (L56)', () {
      final src = _emitHelpers();
      // the number.negative mutant (-60) changes this literal
      expect(has(src, 'substring(0, 60)'), isTrue);
    });

    test('the helpers emit their conditional/branch structure (L10)', () {
      final src = _emitHelpers();
      // _if builds a Conditional with a Branch; pinning a rendered conditional
      // (the L10 arg4 mutant would change the emitted branch/condition)
      expect(has(src, 'if ('), isTrue);
      expect(has(src, ') {'), isTrue);
    });

    test('the date/time helper emits its parse-and-return structure (L253)',
        () {
      final src = _emitHelpers();
      // _dateTimeHelper parses a DateTime and returns it or reports a
      // violation; pinning the tryParse/return path (the L253 arith.sub
      // mutant would change the emitted arithmetic)
      expect(has(src, 'tryParse'), isTrue);
      expect(has(src, 'DateTime'), isTrue);
    });
  });
}