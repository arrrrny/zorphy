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
      // pin the FULL DateTime conditional built through _if (condition + body);
      // the L10 arg4 mutants mangle the _if construction (stray paren/comma or
      // a moved condition argument), so a weak `if (value is String)` check
      // survives one but the full block does not
      expect(
        has(
          src,
          'if (value is String) { final parsed = DateTime.tryParse(value); '
          'if (parsed != null) { return parsed; } }',
        ),
        isTrue,
      );
      // pin conditionals from OTHER _if users with different shapes, so the
      // surviving stray arg4 (which leaves the DateTime block intact) is caught
      expect(has(src, 'if (value == null) { return \'null\'; }'), isTrue);
      expect(has(src, 'if (target.add(value)) { return; }'), isTrue);
      expect(has(src, 'if (!strict) { return; }'), isTrue);
      // type-guard conditionals from the scalar/collection helpers
      expect(has(src, 'if (value is T) { return value; }'), isTrue);
      expect(
        has(src, 'if (value is Map<String, Object?>) { return value; }'),
        isTrue,
      );
      expect(has(src, 'if (value is List<Object?>) { return value; }'), isTrue);
      expect(has(src, 'if (value is double) { return value; }'), isTrue);
      expect(has(src, 'if (value is DateTime) { return value; }'), isTrue);
    });

    test(
      'the date/time helper emits its exact ISO-8601 expectation (L253)',
      () {
        final src = _emitHelpers();
        // L253 arith.sub mutates the hyphen in the 'ISO-8601' string literal to
        // 'ISO+8601'; pinning the exact expected string kills it
        expect(has(src, 'DateTime (ISO-8601 String)'), isTrue);
      },
    );

    test('the enum-from-wire helper parses via fromWire and falls back to '
        'enumByName (#1719)', () {
      final src = _emitHelpers();
      // The wire-custom enum helper (a static `fromWire(String)` + instance
      // `toWire()`) decodes through the `parse` callback inside a
      // try/on Object guard, and falls back to `ZorphyPatchWire.enumByName<T>`
      // on any non-String input, a null parse or a throw.
      expect(has(src, 'T? _boundaryEnumFromWire<T extends Enum>('), isTrue);
      expect(has(src, 'T? Function(String) parse'), isTrue);
      expect(
        has(
          src,
          'if (raw is String) { try { final parsed = parse(raw); '
          'if (parsed != null) { return parsed; } } on Object { '
          'return ZorphyPatchWire.enumByName<T>( values, raw, path, '
          'violations, unknownValue: unknownValue, mode: mode, ); } }',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'return ZorphyPatchWire.enumByName<T>( values, raw, path, '
          'violations, unknownValue: unknownValue, mode: mode, );',
        ),
        isTrue,
      );
    });
  });
}
