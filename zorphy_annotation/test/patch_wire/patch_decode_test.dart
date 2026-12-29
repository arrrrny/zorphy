// Paired test for zorphy_annotation/lib/src/patch_wire/patch_decode.dart.
//
// Issue #1445, AC5: `_opsOf`/`_opsPathOf` recognised only `patchKind`/`ops`
// and ignored the other reserved envelope keys `entityType`/`principalKey`, so
// a partial envelope was misread as a bare patch map. All four
// `ZorphyPatchWire.reservedEnvelopeKeys` must be recognised.
//
// Before the fix the first two tests fail (RED): a map carrying only
// `entityType`/`principalKey` is returned as a bare "ops" map with no violation.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('AC5 _opsOf/_opsPathOf recognise all reserved envelope keys', () {
    test(
      'a map with entityType but no ops is a malformed envelope, not bare',
      () {
        final violations = <FieldViolation>[];
        final ops = ZorphyPatchWire.opsOf(
          {'entityType': 'Thing'},
          '/p',
          violations,
        );
        expect(ops, isNull);
        expect(violations, isNotEmpty);
      },
    );

    test('a map with principalKey but no ops is a malformed envelope', () {
      final violations = <FieldViolation>[];
      final ops = ZorphyPatchWire.opsOf(
        {'principalKey': 'k1'},
        '/p',
        violations,
      );
      expect(ops, isNull);
      expect(violations, isNotEmpty);
    });

    test('opsPathOf reports /ops for every reserved envelope key', () {
      expect(ZorphyPatchWire.opsPathOf({'entityType': 'X'}), '/ops');
      expect(ZorphyPatchWire.opsPathOf({'principalKey': 'k'}), '/ops');
      expect(ZorphyPatchWire.opsPathOf({'patchKind': 'shared'}), '/ops');
      expect(ZorphyPatchWire.opsPathOf({'ops': <String, Object?>{}}), '/ops');
    });

    test('a bare map with no reserved key is still returned as-is (guard)', () {
      final violations = <FieldViolation>[];
      final ops = ZorphyPatchWire.opsOf(
        {'name': 'x', 'count': 1},
        '/p',
        violations,
      );
      expect(ops, {'name': 'x', 'count': 1});
      expect(violations, isEmpty);
      expect(ZorphyPatchWire.opsPathOf({'name': 'x'}), '');
    });
  });
}
