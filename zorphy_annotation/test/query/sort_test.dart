// Paired test for the v2 `zorphy_annotation/lib/src/query/sort.dart` `Sort`
// (zorphy#1444): `Sort.compare` must reuse the type-safe comparator — no raw
// `TypeError` on mismatched `Comparable` runtime types, and `num` pairs compare.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class SortItem {
  final Object? payload;
  const SortItem(this.payload);
}

final ZorphyDescriptorField<SortItem, Object?> payload =
    ZorphyDescriptorField<SortItem, Object?>('payload', (item) => item.payload);

void main() {
  group('v2 Sort.compare', () {
    test('does not throw on mismatched Comparable runtime types', () {
      final sort = Sort<SortItem>(payload);
      expect(
        () => sort.compare(const SortItem(5), const SortItem('str')),
        returnsNormally,
      );
      expect(sort.compare(const SortItem(5), const SortItem('str')), 0);
      expect(sort.compare(const SortItem('str'), const SortItem(5)), 0);
    });

    test('num pairs compare across int and double', () {
      final sort = Sort<SortItem>(payload);
      expect(sort.compare(const SortItem(1), const SortItem(2.5)), lessThan(0));
      expect(
        sort.compare(const SortItem(2.5), const SortItem(1)),
        greaterThan(0),
      );
      expect(sort.compare(const SortItem(2), const SortItem(2.0)), 0);
    });

    test('same-type values still order and descending reverses', () {
      final asc = Sort<SortItem>(payload);
      final desc = Sort<SortItem>(payload, descending: true);
      final ascending = [
        const SortItem('c'),
        const SortItem('a'),
        const SortItem('b'),
      ]..sort(asc.compare);
      expect(ascending.map((i) => i.payload).toList(), ['a', 'b', 'c']);
      final descending = [
        const SortItem('c'),
        const SortItem('a'),
        const SortItem('b'),
      ]..sort(desc.compare);
      expect(descending.map((i) => i.payload).toList(), ['c', 'b', 'a']);
    });

    test('sorting a mixed list does not throw', () {
      final sort = Sort<SortItem>(payload);
      expect(
        () => [
          const SortItem(1),
          const SortItem('x'),
          const SortItem(2.5),
        ].sort(sort.compare),
        returnsNormally,
      );
    });

    test('getter-less field throws the descriptive StateError, not a null-check TypeError', () {
      final noGetter = ZorphyDescriptorField<SortItem, String>('noGetter');
      final sort = Sort<SortItem>(noGetter);
      expect(
        () => sort.compare(const SortItem('a'), const SortItem('b')),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('noGetter'),
          ),
        ),
        reason:
            'Sort.compare must use the shared safe field read, which '
            'throws a StateError naming the field instead of dereferencing '
            'getValue! and throwing a null-check TypeError',
      );
    });
  });
}
