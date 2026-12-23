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
}
