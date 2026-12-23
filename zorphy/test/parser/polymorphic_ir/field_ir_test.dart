// Paired test for zorphy/lib/src/parser/polymorphic_ir/field_ir.dart: the
// per-field flags the emitters branch on and the digest-membership extension
// that now lives beside the field it reads. `includeInDigest` (zorphy#1273) is
// independent of `isIgnored` and of redaction: an excluded field stays complete
// on the wire while leaving the durable identity hash. The `@ZorphyField`
// wire-option overrides `includeIfNull` / `unknownEnumValue` (zorphy#1275)
// default to null and are carried verbatim.

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node() => ZorphyNodeIr(
  className: r'$Config',
  cleanName: 'Config',
  archetype: ArchetypeKind.value,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'config',
);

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

  group('ZorphyNodeDigest.digests (zorphy#1273)', () {
    ZorphyFieldIr field({
      String name = 'target',
      bool ignored = false,
      bool includeInDigest = true,
    }) => ZorphyFieldIr(
      name: name,
      type: 'String',
      isIgnored: ignored,
      includeInDigest: includeInDigest,
    );

    test('no declared identity digests every eligible field', () {
      final node = _node();

      expect(node.identityFields, isEmpty);
      expect(node.digests(field()), isTrue);
      expect(node.digests(field(ignored: true)), isFalse);
      expect(node.digests(field(includeInDigest: false)), isFalse);
    });

    test('a declared identity narrows the digest to its names', () {
      final node = _node().copyWith(identityFields: const ['target']);

      expect(node.digests(field(name: 'target')), isTrue);
      expect(node.digests(field(name: 'requestSlots')), isFalse);
    });
  });
}
