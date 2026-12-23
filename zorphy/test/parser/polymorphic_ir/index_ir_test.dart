// Paired test for zorphy/lib/src/parser/polymorphic_ir/index_ir.dart.

import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

void main() {
  test('plain symbol components camel-join into the effective name', () {
    const index = ZorphyIndexIr(fields: ['sellerId', 'channel']);
    expect(index.effectiveName, 'sellerIdChannel');
  });

  test('nested path segments camel-join into a legal Dart identifier', () {
    const index = ZorphyIndexIr(fields: ['current.observedAtMillis']);
    expect(index.effectiveName, 'currentObservedAtMillis');
    expect(index.effectiveName, isNot(contains('.')));
  });

  test('a declared name wins over the derived name', () {
    const index = ZorphyIndexIr(
      name: 'byObservedAt',
      fields: ['current.observedAtMillis'],
    );
    expect(index.effectiveName, 'byObservedAt');
  });

  test('an empty component list has no effective name', () {
    expect(const ZorphyIndexIr(fields: []).effectiveName, '');
  });
}
