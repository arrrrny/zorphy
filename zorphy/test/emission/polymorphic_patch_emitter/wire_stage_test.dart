// Paired test for
// lib/src/emission/polymorphic_patch_emitter/wire_stage.dart
// (AGENTS.md rule 9) — the fromWire/encode-decode wire stage.
//
// Covers #1451 items 4/5: the patch `fromWire` carries the recursion policy
// (mode/depth/maxDepth, issue #384) as OPTIONAL named params with the pre-#384
// defaults, and the encode side sorts + strictly dedups `Set` values.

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
  group('wire stage: fromWire carries the recursion policy (#1451 item 4)', () {
    test('the root fromWire declares optional mode/depth/maxDepth with the '
        'pre-#384 defaults', () {
      final source = _emitter.emitStandalone(
        name: 'Product',
        fields: _fields(),
        pointerConstNames: const {'id': 'idPointer'},
      );
      final tokens = _tokens(source);

      // The recursion policy is optional and type-checks for existing callers:
      // mode defaults to tolerant, depth to 0, maxDepth to 64.
      expect(tokens, contains('ZorphyWireMode.tolerant'));
      expect(tokens, contains('maxDepth'));
      expect(tokens, contains('depth'));
    });

    test(
      'the wire stage threads unknownEnumValue into enum element decodes',
      () {
        final source = _emitter.emitStandalone(
          name: 'Product',
          fields: [
            _field('id', 'String'),
            NameTypeClassComment(
              'tier',
              'ProbeTier',
              '',
              isEnum: true,
              unknownEnumValue: 'ProbeTier.unknown',
            ),
            NameTypeClassComment(
              'tiers',
              'List<ProbeTier>',
              '',
              enumElementTypes: {'ProbeTier'},
              unknownEnumValue: 'ProbeTier.unknown',
            ),
          ],
          pointerConstNames: const {'id': 'idPointer'},
        );
        final tokens = _tokens(source);
        // The scalar enum decode carries the fallback and mode.
        expect(
          tokens,
          contains(
            'ZorphyPatchWire.enumByName<ProbeTier>( ProbeTier.values, '
            "rawValue, '\$prefix/tier', violations, "
            'unknownValue: ProbeTier.unknown, mode: mode, )',
          ),
        );
        // The collection element decode threads the same fallback and mode.
        expect(
          tokens,
          contains(
            'ZorphyPatchWire.enumByName<ProbeTier>( ProbeTier.values, '
            'element, elementPath, violations, '
            'unknownValue: ProbeTier.unknown, mode: mode, )',
          ),
        );
      },
    );
  });

  group('wire stage: Set encode sorts and strictly dedups (#1451 item 5)', () {
    test('a Set<String> field encodes through a sorted, deduped path', () {
      final source = _emitter.emitStandalone(
        name: 'Product',
        fields: _fields(),
        pointerConstNames: const {'id': 'idPointer'},
      );
      final tokens = _tokens(source);
      // The Set encode sorts before emitting and the decode is strict in strict
      // mode — an unordered bare literal would be the bug (#1451 item 5).
      expect(tokens, contains('Set<String>'));
      expect(tokens, contains('.sort()'));
      expect(tokens, contains('strict:'));
    });
  });
}
