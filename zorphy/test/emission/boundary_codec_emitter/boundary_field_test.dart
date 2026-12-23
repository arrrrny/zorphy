// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/boundary_field.dart.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';

void main() {
  test('wire options default to null and wireKey honors wireName', () {
    const field = BoundaryField(
      name: 'tier',
      type: 'ProbeTier',
      wireName: 'tier_code',
    );
    expect(field.wireKey, 'tier_code');
    expect(field.baseType, 'ProbeTier');
    expect(field.includeIfNull, isNull);
    expect(field.unknownEnumValue, isNull);
  });

  test('includeIfNull and unknownEnumValue are carried from the IR', () {
    const field = BoundaryField(
      name: 'tier',
      type: 'ProbeTier?',
      includeIfNull: false,
      unknownEnumValue: 'ProbeTier.unknown',
    );
    expect(field.isNullable, isTrue);
    expect(field.includeIfNull, isFalse);
    expect(field.unknownEnumValue, 'ProbeTier.unknown');
  });
}
