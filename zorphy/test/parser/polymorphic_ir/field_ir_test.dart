// Paired test for zorphy/lib/src/parser/polymorphic_ir/field_ir.dart.

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

void main() {
  test('the field IR carries @ZorphyField wire-option overrides', () {
    const field = ZorphyFieldIr(
      name: 'tier',
      type: 'ProbeTier',
      wireName: 'tier_code',
      isIgnored: true,
      includeIfNull: false,
      unknownEnumValue: 'ProbeTier.unknown',
    );
    expect(field.wireName, 'tier_code');
    expect(field.isIgnored, isTrue);
    expect(field.includeIfNull, isFalse);
    expect(field.unknownEnumValue, 'ProbeTier.unknown');
  });

  test('wire-option overrides default to null', () {
    const field = ZorphyFieldIr(name: 'id', type: 'String');
    expect(field.includeIfNull, isNull);
    expect(field.unknownEnumValue, isNull);
  });
}
