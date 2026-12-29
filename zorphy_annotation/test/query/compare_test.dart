// Paired test for the shared `zorphy_annotation/lib/src/query/compare.dart`
// helper (zorphy#1444): the type-safe comparator reused by `_cmp`,
// `ZorphySort.compare`, `ZorphyKeySort.compare` and the v2 `Sort.compare`.
// A `num` pair compares; mismatched `Comparable` runtime types are
// incomparable (null) instead of throwing a raw `TypeError`.

import 'package:test/test.dart';
import 'package:zorphy_annotation/src/query/compare.dart';

class _Rank implements Comparable<_Rank> {
  const _Rank(this.value);
  final int value;

  @override
  int compareTo(_Rank other) => value.compareTo(other.value);
}

class _SpecialRank extends _Rank {
  const _SpecialRank(super.value);
}

void main() {
  group('compareComparable', () {
    test('same runtime type compares naturally', () {
      expect(compareComparable(1, 2), lessThan(0));
      expect(compareComparable(2, 1), greaterThan(0));
      expect(compareComparable(2, 2), 0);
      expect(compareComparable('a', 'b'), lessThan(0));
      expect(compareComparable('b', 'a'), greaterThan(0));
    });

    test('num pairs compare across int and double', () {
      expect(compareComparable(1, 2.5), lessThan(0));
      expect(compareComparable(2.5, 1), greaterThan(0));
      expect(compareComparable(2, 2.0), 0);
      expect(compareComparable(-1, -2.5), greaterThan(0));
    });

    test('a Comparable subclass compares with its base', () {
      expect(
        compareComparable(const _SpecialRank(2), const _Rank(1)),
        greaterThan(0),
      );
      expect(
        compareComparable(const _Rank(1), const _SpecialRank(2)),
        lessThan(0),
      );
    });

    test(
      'mismatched Comparable runtime types are incomparable, not a throw',
      () {
        expect(compareComparable(1, 'a'), isNull);
        expect(compareComparable('a', 1), isNull);
        expect(compareComparable(1.5, 'a'), isNull);
        expect(compareComparable('a', 1.5), isNull);
      },
    );

    test('non-Comparable operands are incomparable', () {
      expect(compareComparable(Object(), Object()), isNull);
      expect(compareComparable(null, 1), isNull);
      expect(compareComparable(1, null), isNull);
      expect(compareComparable(null, null), isNull);
    });
  });
}
