// Paired test for zorphy_annotation/lib/src/patch_wire/wire_value.dart:
// the _enumByName value coercion with an unknownValue fallback (issue #1275).

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum _Status { open, closed, unknown }

void main() {
  test('unknownValue applies to a String wire name in tolerant mode only', () {
    final tolerant = <FieldViolation>[];
    expect(
      ZorphyPatchWire.enumByName(
        _Status.values,
        'archived',
        '/status',
        tolerant,
        unknownValue: _Status.unknown,
      ),
      _Status.unknown,
    );
    expect(tolerant, isEmpty);

    final strict = <FieldViolation>[];
    expect(
      ZorphyPatchWire.enumByName(
        _Status.values,
        'archived',
        '/status',
        strict,
        unknownValue: _Status.unknown,
        mode: ZorphyWireMode.strict,
      ),
      isNull,
    );
    expect(strict, hasLength(1));
  });

  test('an in-process enum value of the right type wins over fallback', () {
    final violations = <FieldViolation>[];
    expect(
      ZorphyPatchWire.enumByName(
        _Status.values,
        _Status.closed,
        '/status',
        violations,
        unknownValue: _Status.unknown,
      ),
      _Status.closed,
    );
    expect(violations, isEmpty);
  });

  group('AC4 DateTime map keys enforce the ISO calendar (#1445)', () {
    test('an out-of-range calendar day in an extended date is a violation', () {
      final violations = <FieldViolation>[];
      final key = ZorphyPatchWire.mapKey<DateTime>(
        '2020-01-42',
        '/k',
        violations,
      );
      expect(key, isNull);
      expect(violations, isNotEmpty);
    });

    test('an out-of-range day in a compact date is a violation', () {
      final violations = <FieldViolation>[];
      final key = ZorphyPatchWire.mapKey<DateTime>(
        '20200142',
        '/k',
        violations,
      );
      expect(key, isNull);
      expect(violations, isNotEmpty);
    });

    test('an out-of-range month in a compact date is a violation', () {
      final violations = <FieldViolation>[];
      final key = ZorphyPatchWire.mapKey<DateTime>(
        '20201311',
        '/k',
        violations,
      );
      expect(key, isNull);
      expect(violations, isNotEmpty);
    });

    test('a valid extended and compact date key still parse (guards)', () {
      final extended = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapKey<DateTime>(
          '2020-01-11T00:00:00.000Z',
          '/k',
          extended,
        ),
        isNotNull,
      );
      expect(extended, isEmpty);

      final compact = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapKey<DateTime>('20200111', '/k', compact),
        isNotNull,
      );
      expect(compact, isEmpty);
    });
  });
}
