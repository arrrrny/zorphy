// Paired test for zorphy_annotation/lib/src/patch_wire.dart: the public
// ZorphyPatchWire.enumByName seam with an unknownEnumValue fallback (issue #1275).

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum _Tier { free, pro, unknown }

void main() {
  group('ZorphyPatchWire.enumByName unknownValue', () {
    test('a known name still resolves to its constant', () {
      final violations = <FieldViolation>[];
      final result = ZorphyPatchWire.enumByName(
        _Tier.values,
        'pro',
        '/tier',
        violations,
        unknownValue: _Tier.unknown,
      );
      expect(result, _Tier.pro);
      expect(violations, isEmpty);
    });

    test(
      'an unrecognized name falls back in tolerant mode without violations',
      () {
        final violations = <FieldViolation>[];
        final result = ZorphyPatchWire.enumByName(
          _Tier.values,
          'enterprise',
          '/tier',
          violations,
          unknownValue: _Tier.unknown,
          mode: ZorphyWireMode.tolerant,
        );
        expect(result, _Tier.unknown);
        expect(violations, isEmpty);
      },
    );

    test('strict mode still records a violation for an unrecognized name', () {
      final violations = <FieldViolation>[];
      final result = ZorphyPatchWire.enumByName(
        _Tier.values,
        'enterprise',
        '/tier',
        violations,
        unknownValue: _Tier.unknown,
        mode: ZorphyWireMode.strict,
      );
      expect(result, isNull);
      expect(violations.single.path, '/tier');
    });

    test('without unknownValue an unrecognized name records a violation', () {
      final violations = <FieldViolation>[];
      final result = ZorphyPatchWire.enumByName(
        _Tier.values,
        'enterprise',
        '/tier',
        violations,
      );
      expect(result, isNull);
      expect(violations.single.path, '/tier');
    });
  });

  group('ZorphyPatchWire.setValue strict duplicate detection', () {
    test(
      'a strict duplicate reports an RFC 6901 path to the second element',
      () {
        final violations = <FieldViolation>[];
        final result = ZorphyPatchWire.setValue<String>(
          ['a', 'a'],
          '/tags',
          violations,
          strict: true,
          decodeElement: (value, path, violations) =>
              ZorphyPatchWire.as<String>(value, path, violations),
        );
        expect(result, isNull);
        expect(violations.single.code, 'duplicateElement');
        expect(violations.single.path, '/tags/1');
      },
    );
  });
}
