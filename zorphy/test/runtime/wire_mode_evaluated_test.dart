import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  test('wire modes preserve their public vocabulary and order', () {
    expect(ZorphyWireMode.values, [
      ZorphyWireMode.tolerant,
      ZorphyWireMode.strict,
    ]);
    expect(ZorphyWireMode.tolerant.name, 'tolerant');
    expect(ZorphyWireMode.strict.name, 'strict');
    expect(ZorphyWireMode.tolerant.index, 0);
    expect(ZorphyWireMode.strict.index, 1);
  });
}
