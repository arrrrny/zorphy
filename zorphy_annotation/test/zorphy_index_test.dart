import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ZorphyIndex annotation form', () {
    test('normalizes a single symbol and an ordered list', () {
      expect(const ZorphyIndex(#id).componentSymbols, [const Symbol('id')]);
      expect(const ZorphyIndex([#sellerId, #sku]).componentSymbols, [
        const Symbol('sellerId'),
        const Symbol('sku'),
      ]);
    });

    test('unique defaults to false and is carried when declared', () {
      expect(const ZorphyIndex(#id).unique, isFalse);
      expect(const ZorphyIndex(#id, unique: true).unique, isTrue);
    });

    test('rejects a value that is neither a Symbol nor a List<Symbol>', () {
      expect(() => const ZorphyIndex(42).componentSymbols, throwsArgumentError);
    });

    // Issue #1210: a consumer enabling `strict-inference` gets
    // inference_failure_on_instance_creation on `@ZorphyIndex([...])` when the
    // unconstrained type parameter falls back to `dynamic`. The explicit
    // `T extends Object?` bound (the same type set as no bound) makes that
    // fallback the bound instead, which is what the analyzer accepts.
    test('a bare annotation instantiates T from its bound, not dynamic', () {
      expect(const ZorphyIndex(#id).runtimeType, ZorphyIndex<Object?>);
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
