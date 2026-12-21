// Mirrored asserting test for lib/src/helpers/field_cast.dart (AGENTS.md §3.9):
// promotedCast() is the cast at a site where a preceding `== null` check
// already promoted the operand to non-null (arrrrny/zorphy#1160).

import 'package:test/test.dart';
import 'package:zorphy/src/helpers.dart';

void main() {
  group('promotedCast', () {
    test('drops the cast when the target is the non-nullable top type', () {
      expect(promotedCast('payload', 'Object'), 'payload');
      expect(promotedCast('payload', ' Object '), 'payload');
    });

    test('drops the cast when the target is Object?', () {
      expect(promotedCast('payload', 'Object?'), 'payload');
    });

    test('keeps the narrowing cast for a narrower target', () {
      expect(promotedCast('payload', 'String'), 'payload as String');
      expect(promotedCast('payload', 'int'), 'payload as int');
    });
  });

  group('copyWithCarrierCast', () {
    test('drops the cast when target and carrier are the same nullable type '
        '(arrrrny/zorphy#1236)', () {
      expect(
        copyWithCarrierCast(
          'value',
          carrierType: 'DateTime?',
          targetType: 'DateTime?',
        ),
        'value',
      );
      expect(
        copyWithCarrierCast(
          'value',
          carrierType: 'Map<String, Object?>?',
          targetType: 'Map<String, Object?>?',
        ),
        'value',
      );
      expect(
        copyWithCarrierCast(
          'value',
          carrierType: ' Object? ',
          targetType: 'Object?',
        ),
        'value',
      );
    });

    test('keeps the cast when a nullable target narrows the carrier type '
        '(arrrrny/zorphy#1236)', () {
      expect(
        copyWithCarrierCast(
          'value',
          carrierType: 'Animal?',
          targetType: 'Dog?',
        ),
        'value as Dog?',
      );
      expect(
        copyWithCarrierCast(
          'value',
          carrierType: 'Object?',
          targetType: 'String?',
        ),
        'value as String?',
      );
    });

    test('keeps the narrowing cast for a non-nullable target', () {
      expect(
        copyWithCarrierCast(
          'value',
          carrierType: 'String',
          targetType: 'String',
        ),
        'value as String',
      );
      expect(
        copyWithCarrierCast(
          'value',
          carrierType: 'Object',
          targetType: 'Object',
        ),
        'value as Object',
      );
    });
  });
}
