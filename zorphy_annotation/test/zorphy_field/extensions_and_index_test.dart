// Paired mirror of `lib/src/zorphy_field/extensions_and_index.dart`
// (issue #1578): the part keeps only the query-free helpers —
// `ZorphyFieldListX.byPointer` and `ZorphyIndex` — after the predicate
// builder extensions moved to `zorphy_query_predicates.dart`.
library;

import 'package:test/test.dart';

import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Pair {
  const Pair(this.id, this.price);

  final String id;
  final double price;

  Pair copyWith({String? id, double? price}) =>
      Pair(id ?? this.id, price ?? this.price);

  static String _getId(Pair p) => p.id;
  static Pair _setId(Pair p, String v) => p.copyWith(id: v);
  static double _getPrice(Pair p) => p.price;
  static Pair _setPrice(Pair p, double v) => p.copyWith(price: v);
}

final _all = <ZorphyField<Pair, Object?>>[
  ZorphyField<Pair, Object?>(
    name: 'id',
    jsonKey: 'id',
    pointer: '/id',
    get: (p) => p.id,
    set: (p, v) => p.copyWith(id: v as String),
  ),
  ZorphyField<Pair, Object?>(
    name: 'price',
    jsonKey: 'price',
    pointer: '/price',
    get: (p) => p.price,
    set: (p, v) => p.copyWith(price: v as double),
  ),
];

void main() {
  group('ZorphyFieldListX.byPointer (issue #1578 — stayed in the part)', () {
    test('resolves a field by its RFC 6901 pointer', () {
      expect(_all.byPointer('/price'), same(_all[1]));
      expect(_all.byPointer('/id'), same(_all[0]));
    });

    test('returns null for an unknown pointer', () {
      expect(_all.byPointer('/missing'), isNull);
      expect(_all.byPointer(''), isNull);
    });
  });

  group('ZorphyIndex (issue #1578 — stayed in the part)', () {
    test('symbol form records the component symbol and empty fields', () {
      final index = const ZorphyIndex(#price);
      expect(index.name, isEmpty);
      expect(index.unique, isFalse);
      expect(index.declared, #price);
      expect(index.componentSymbols, [#price]);
      expect(index.fields, isEmpty);
      expect(index.nestedPaths, isNull);
    });

    test('multi-symbol form preserves order', () {
      final index = const ZorphyIndex([#sellerId, #sku], unique: true);
      expect(index.componentSymbols, [#sellerId, #sku]);
      expect(index.unique, isTrue);
    });

    test('path form carries nestedPaths and no symbols', () {
      final index = const ZorphyIndex.path(['current.observedAtMillis']);
      expect(index.nestedPaths, ['current.observedAtMillis']);
      expect(index.componentSymbols, isEmpty);
      expect(index.declared, ['current.observedAtMillis']);
    });

    test('define form carries the runtime fields and name', () {
      final index = ZorphyIndex.define(
        name: 'priceIndex',
        fields: [_all[1]],
        unique: true,
      );
      expect(index.name, 'priceIndex');
      expect(index.fields, [_all[1]]);
      expect(index.unique, isTrue);
      expect(index.declared, isNull);
      expect(index.componentSymbols, isEmpty);
    });

    test('rejects a non-Symbol, non-List components value', () {
      expect(() => const ZorphyIndex(42).componentSymbols, throwsArgumentError);
    });

    test('toString names the index and its fields when defined', () {
      expect(const ZorphyIndex(#price).toString(), contains('declared: Symbol("price")'));
      expect(
        ZorphyIndex.define(
          name: 'priceIndex',
          fields: [_all[1]],
        ).toString(),
        contains('priceIndex: [price]'),
      );
    });
  });
}