// Paired test for `zorphy_annotation/lib/src/query/query_iterables.dart`
// `ZorphyQueryIterableExt` (zorphy#1585, CQ09). `filter` is lazy and returns
// the original iterable unchanged for a null filter; `orderBy` materializes a
// new sorted `List` and never mutates the source.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class Item {
  final String name;
  final int qty;

  const Item(this.name, this.qty);
}

final ZorphyDescriptorField<Item, String> name =
    ZorphyDescriptorField<Item, String>('name', (e) => e.name);
final ZorphyDescriptorField<Item, int> qty = ZorphyDescriptorField<Item, int>(
  'qty',
  (e) => e.qty,
);

final List<Item> items = [
  const Item('c', 3),
  const Item('a', 1),
  const Item('b', 2),
];

void main() {
  group('ZorphyQueryIterableExt.filter', () {
    test('a null filter returns the original iterable unchanged', () {
      expect(items.filter(null), same(items));
    });

    test('keeps matching elements in source order', () {
      final result = items.filter(Eq<Item, int>(qty, 2)).toList();
      expect(result, [const Item('b', 2)]);
    });

    test('returns an Iterable (lazy), not a List', () {
      expect(items.filter(null), isA<Iterable<Item>>());
      expect(items.filter(Eq<Item, String>(name, 'a')), isA<Iterable<Item>>());
    });

    test('empty input stays empty', () {
      expect(<Item>[].filter(Eq<Item, int>(qty, 1)), isEmpty);
    });

    test('no match yields empty and leaves the source untouched', () {
      final source = <Item>[const Item('x', 1)];
      expect(source.filter(Eq<Item, int>(qty, 99)), isEmpty);
      expect(source, [const Item('x', 1)]);
    });
  });

  group('ZorphyQueryIterableExt.orderBy', () {
    test('a null sort returns a new list with the same elements and does not '
        'mutate the source', () {
      final source = <Item>[...items];
      final result = source.orderBy(null);
      expect(result, isA<List<Item>>());
      expect(result, [...items]);
      expect(identical(result, source), isFalse);
      expect(source, [...items]); // original order preserved
    });

    test('sorts ascending and descending without mutating the source', () {
      final source = <Item>[...items];
      final asc = source.orderBy(Sort<Item>(qty));
      final desc = source.orderBy(Sort<Item>(qty, descending: true));
      expect(asc.map((e) => e.qty), [1, 2, 3]);
      expect(desc.map((e) => e.qty), [3, 2, 1]);
      expect(source.map((e) => e.qty), [3, 1, 2]); // original order preserved
    });

    test('works on a non-list Iterable (a Set) and materializes to a List', () {
      final set = <Item>{const Item('b', 2), const Item('a', 1)};
      final sorted = set.orderBy(Sort<Item>(qty));
      expect(sorted, isA<List<Item>>());
      expect(sorted.map((e) => e.qty), [1, 2]);
    });

    test('empty and single-element iterables', () {
      expect(<Item>[].orderBy(Sort<Item>(qty)), isEmpty);
      expect([const Item('s', 7)].orderBy(Sort<Item>(qty)), [
        const Item('s', 7),
      ]);
    });

    test('sorting by a String field orders lexicographically', () {
      final sorted = items.orderBy(Sort<Item>(name));
      expect(sorted.map((e) => e.name), ['a', 'b', 'c']);
    });
  });
}
