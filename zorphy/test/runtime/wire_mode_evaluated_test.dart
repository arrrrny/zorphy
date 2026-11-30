import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  test('wire modes preserve their public vocabulary and order', () {
    expect(ZorphyWireMode.values, [
      ZorphyWireMode.tolerant,
      ZorphyWireMode.strict,
    ]);
  });
}
