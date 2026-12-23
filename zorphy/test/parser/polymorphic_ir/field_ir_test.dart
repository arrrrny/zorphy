// Paired test for zorphy/lib/src/parser/polymorphic_ir/field_ir.dart: the
// per-field flags the emitters branch on. `includeInDigest` (zorphy#1273) is
// independent of `isIgnored` and of redaction: an excluded field stays complete
// on the wire while leaving the durable identity hash.

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

void main() {
  group('ZorphyFieldIr.includeInDigest (zorphy#1273)', () {
    test('defaults to true', () {
      const field = ZorphyFieldIr(name: 'target', type: 'String');

      expect(field.includeInDigest, isTrue);
    });

    test('explicit false is carried without touching the wire identity', () {
      const field = ZorphyFieldIr(
        name: 'requestSlots',
        type: 'String',
        wireName: 'request_slots',
        includeInDigest: false,
      );

      expect(field.includeInDigest, isFalse);
      expect(field.isIgnored, isFalse, reason: 'the wire form stays complete');
      expect(field.wireName, 'request_slots');
    });

    test('ignore and includeInDigest are separate axes', () {
      const ignored = ZorphyFieldIr(
        name: 'secret',
        type: 'String',
        isIgnored: true,
      );
      const excluded = ZorphyFieldIr(
        name: 'nonce',
        type: 'String',
        includeInDigest: false,
      );

      expect(ignored.includeInDigest, isTrue);
      expect(excluded.isIgnored, isFalse);
    });
  });
}
