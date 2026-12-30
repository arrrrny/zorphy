// Mirrored asserting test for
// lib/src/emission/polymorphic_patch_emitter/method_helpers.dart (AGENTS.md
// §3.9).
//
// method_helpers holds the `Map` key encode/decode arms of
// PolymorphicPatchEmitter: the nullable-enum key strip (`length - 1` plus the
// `$value == null` guard), the dynamic-key passthrough (`bare == 'dynamic'`),
// and the String key decode arm (`type == 'String' || type == 'dynamic'`).
// Each arm is pinned by the exact emitted expression, so an operator/operand
// mutation (arith.sub, op.eq, or) changes the string and the test fails.
//
// The fixtures are the key positions the existing suite did not exercise:
// a NULLABLE enum key (`Map<Status?, String>`), a DYNAMIC key
// (`Map<dynamic, String>`), and a plain String key DECODE (`Map<String, int>`).

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

NameTypeClassComment field(
  String name,
  String type, {
  Set<String> enumElementTypes = const {},
}) => NameTypeClassComment(name, type, '', enumElementTypes: enumElementTypes);

const _emitter = PolymorphicPatchEmitter();

/// Whitespace-insensitive, token-exact containment: the builtin mutation rules
/// flip operators and swap/clear tokens, never whitespace. Formatter-only
/// wrapping (`( ` and `, )` from an 80-col reflow) is stripped so the
/// assertion stays token-exact across layouts.
String _normalize(String s) => s
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'\(\s'), '(')
    .replaceAll(RegExp(r',\s*\)'), ')');

bool has(String src, String expected) =>
    _normalize(src).contains(_normalize(expected));

void main() {
  group('map key encode/decode arms (#1303)', () {
    test('a nullable enum key strips the ? and null-guards both sides', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          field('byKey', 'Map<Status?, String>', enumElementTypes: {'Status'}),
        ],
      );
      // encode: the '?' is stripped to Status, then the null guard + .name
      expect(
        has(src, 'MapEntry(key == null ? null : EnumName(key!).name, value)'),
        isTrue,
      );
      // decode key: null guard, then enumByName behind it, value as<String>
      expect(
        has(src, 'key == null ? null : ZorphyPatchWire.enumByName<Status>('),
        isTrue,
      );
      expect(
        has(src, 'ZorphyPatchWire.as<String>(entry, entryPath, violations)'),
        isTrue,
      );
    });

    test('a dynamic key passes through only when it is a String, and decodes '
        'through as<dynamic>', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('dynKey', 'Map<dynamic, String>')],
      );
      expect(
        has(src, 'MapEntry(key is String ? key : key.toString(), value)'),
        isTrue,
      );
      // decode key: the dynamic arm of `_readKeyValue` (== 'String' ||
      // == 'dynamic'), distinct from the String arm a String key pins
      expect(
        has(src, 'ZorphyPatchWire.as<dynamic>(key, keyPath, violations)'),
        isTrue,
      );
    });

    test('a String key encodes verbatim and decodes through as<String>', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('strKey', 'Map<String, int>')],
      );
      expect(has(src, 'MapEntry(key, value)'), isTrue);
      expect(
        has(src, 'ZorphyPatchWire.as<String>(key, keyPath, violations)'),
        isTrue,
      );
    });

    test('a non-String key decodes through mapKey, not the value reader', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('byInt', 'Map<int, String>')],
      );
      expect(
        has(src, 'ZorphyPatchWire.mapKey<int>(key, keyPath, violations)'),
        isTrue,
      );
      expect(has(src, 'ZorphyPatchWire.as<int>(key'), isFalse);
    });

    test('an enum key threads mode and only its own fallback', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [
          NameTypeClassComment(
            'statuses',
            'Map<Status, Tier>',
            '',
            enumElementTypes: {'Status', 'Tier'},
            unknownEnumValue: 'Tier.unknown',
          ),
        ],
      );
      expect(
        has(
          src,
          'ZorphyPatchWire.enumByName<Status>(Status.values, key, keyPath, '
          'violations, mode: mode)',
        ),
        isTrue,
      );
      expect(
        has(
          src,
          'ZorphyPatchWire.enumByName<Tier>(Tier.values, entry, entryPath, '
          'violations, unknownValue: Tier.unknown, mode: mode)',
        ),
        isTrue,
      );
    });
  });

  group('set delta decode arm (#1462, #1451 strict parity)', () {
    test('the whole-value Set branch decodes through setValue with strict '
        'duplicate detection', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('tags', 'Set<String>')],
      );
      expect(
        has(
          src,
          'if (rawValue is List) { final decoded = '
          'ZorphyPatchWire.setValue<String>(rawValue, '
          "'\$prefix/tags', violations, "
          'strict: mode == ZorphyWireMode.strict, '
          'decodeElement: (element, elementPath, violations) => '
          'ZorphyPatchWire.as<String>(element, elementPath, violations)); '
          'return decoded == null ? null : '
          'PatchValue<Set<String>>.set(decoded); }',
        ),
        isTrue,
      );
    });

    test('the delta branch reads a SetPatchDelta through setDelta', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('tags', 'Set<String>')],
      );
      expect(
        has(
          src,
          'if (rawValue is Map) { final decoded = '
          'ZorphyPatchWire.setDelta<String>(rawValue, '
          "'\$prefix/tags', violations, "
          '(element, elementPath, violations) => '
          'ZorphyPatchWire.as<String>(element, elementPath, violations)); '
          'return decoded == null ? null : '
          'PatchValue<Set<String>>.delta(decoded); }',
        ),
        isTrue,
      );
    });

    test('an unknown Set wire shape records a violation', () {
      final src = _emitter.emitStandalone(
        name: 'Doc',
        fields: [field('tags', 'Set<String>')],
      );
      expect(
        has(
          src,
          "violations.add(FieldViolation(path: '\$prefix/tags', "
          "expected: 'Set<Object?> or a set delta', "
          'actual: ZorphyPatchWire.describe(rawValue)));',
        ),
        isTrue,
      );
    });
  });
}
