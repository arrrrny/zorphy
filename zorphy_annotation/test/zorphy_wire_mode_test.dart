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
      // Mirrors the generated `fromWire({ZorphyWireMode mode = tolerant})`.
      ZorphyWireMode resolve({ZorphyWireMode mode = ZorphyWireMode.tolerant}) =>
          mode;
      expect(resolve(), ZorphyWireMode.tolerant);
      expect(resolve(mode: ZorphyWireMode.strict), ZorphyWireMode.strict);
    });
  });
}
