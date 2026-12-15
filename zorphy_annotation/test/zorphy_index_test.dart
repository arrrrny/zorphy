import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ZorphyIndex annotation form', () {
    test('normalizes a single symbol and an ordered list', () {
      expect(const ZorphyIndex<Object>(#id).componentSymbols, [
        const Symbol('id'),
      ]);
      expect(const ZorphyIndex<Object>([#sellerId, #sku]).componentSymbols, [
        const Symbol('sellerId'),
        const Symbol('sku'),
      ]);
    });

    test('unique defaults to false and is carried when declared', () {
      expect(const ZorphyIndex<Object>(#id).unique, isFalse);
      expect(const ZorphyIndex<Object>(#id, unique: true).unique, isTrue);
    });

    test('rejects a value that is neither a Symbol nor a List<Symbol>', () {
      expect(
        () => const ZorphyIndex<Object>(42).componentSymbols,
        throwsArgumentError,
      );
    });
  });

  group('ZorphyIndex runtime contract', () {
    test('carries the name, ordered fields and uniqueness', () {
      final field = ZorphyField<Object, Object?>(
        name: 'id',
        jsonKey: 'id',
        pointer: '/id',
        get: (entity) => entity,
        set: (entity, value) => entity,
      );
      final index = ZorphyIndex<Object>.define(
        name: 'id',
        fields: [field],
        unique: true,
      );
      expect(index.name, 'id');
      expect(index.fields, [same(field)]);
      expect(index.unique, isTrue);
    });
  });
}
