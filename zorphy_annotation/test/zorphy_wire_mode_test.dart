// Paired test for zorphy_annotation/lib/src/zorphy_wire_mode.dart (§3.9).
// ZorphyWireMode is the schema-evolution policy threaded into generated wire
// codecs; its two members are the tolerant/strict ends of the axis documented
// in the source.

import 'package:test/test.dart';
import 'package:zorphy_annotation/src/zorphy_wire_mode.dart';

void main() {
  group('ZorphyWireMode', () {
    test('has exactly the two policies: tolerant and strict', () {
      expect(ZorphyWireMode.values.map((e) => e.name), ['tolerant', 'strict']);
    });

    test('the policies are distinct (no accidental duplicate)', () {
      expect(ZorphyWireMode.tolerant, isNot(ZorphyWireMode.strict));
      expect(ZorphyWireMode.values, hasLength(2));
    });
  });
}
