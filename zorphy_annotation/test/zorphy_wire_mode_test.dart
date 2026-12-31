// Paired test for `zorphy_annotation/lib/src/zorphy_wire_mode.dart`
// `ZorphyWireMode` (zorphy#1585, CQ09). Pins the public enum surface — the two
// policies, their names, order and distinctness — that generated wire codecs
// thread as the named `mode` parameter (defaulting to `tolerant`).

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ZorphyWireMode public surface', () {
    test('has exactly the two documented policies in order', () {
      expect(ZorphyWireMode.values.length, 2);
      expect(ZorphyWireMode.values.map((e) => e.name).toList(), [
        'tolerant',
        'strict',
      ]);
    });

    test('each policy has a stable index and a distinct name', () {
      expect(ZorphyWireMode.tolerant.index, 0);
      expect(ZorphyWireMode.strict.index, 1);
      expect(ZorphyWireMode.tolerant.name, 'tolerant');
      expect(ZorphyWireMode.strict.name, 'strict');
      expect(ZorphyWireMode.tolerant, isNot(ZorphyWireMode.strict));
    });

    test('a consumer can switch exhaustively over the two policies', () {
      String describe(ZorphyWireMode mode) => switch (mode) {
        ZorphyWireMode.tolerant => 'additive keys ignored',
        ZorphyWireMode.strict => 'unknown keys rejected',
      };

      expect(describe(ZorphyWireMode.tolerant), 'additive keys ignored');
      expect(describe(ZorphyWireMode.strict), 'unknown keys rejected');
    });

    test('a codec not told a mode defaults to tolerant', () {
      // A real default-taking call through the library, not a local lambda:
      // an unrecognized wire name resolves to `unknownValue` with no
      // violation when the mode is left out (tolerant), and is refused under
      // strict. Pins the actual `ZorphyPatchWire.enumByName` default.
      final tolerantViolations = <FieldViolation>[];
      final tolerant = ZorphyPatchWire.enumByName<ZorphyWireMode>(
        ZorphyWireMode.values,
        'not-a-member',
        '/mode',
        tolerantViolations,
        unknownValue: ZorphyWireMode.tolerant,
      );
      expect(tolerant, ZorphyWireMode.tolerant);
      expect(tolerantViolations, isEmpty);

      final strictViolations = <FieldViolation>[];
      final strict = ZorphyPatchWire.enumByName<ZorphyWireMode>(
        ZorphyWireMode.values,
        'not-a-member',
        '/mode',
        strictViolations,
        unknownValue: ZorphyWireMode.tolerant,
        mode: ZorphyWireMode.strict,
      );
      expect(strict, isNull);
      expect(strictViolations, hasLength(1));
    });
  });
}
