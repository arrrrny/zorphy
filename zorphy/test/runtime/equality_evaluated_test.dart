import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('equality comparator identity', () {
    test('list comparators compare by concrete generic runtime type', () {
      const first = ListEquality<Object?>();
      const second = ListEquality<Object?>();
      const narrower = ListEquality<int>();

      expect(first, equals(second));
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(equals(narrower)));
      expect(first, isNot(equals(Object())));
    });

    test('map comparators compare by concrete generic runtime type', () {
      const first = MapEquality<Object?, Object?>();
      const second = MapEquality<Object?, Object?>();
      const narrower = MapEquality<String, int>();

      expect(first, equals(second));
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(equals(narrower)));
      expect(first, isNot(equals(Object())));
    });
  });

  group('ListEquality.equals', () {
    const equality = ListEquality<Object?>();

    test('handles identity, nulls, and empty lists', () {
      final list = <Object?>[1];
      expect(equality.equals(list, list), isTrue);
      expect(equality.equals(null, null), isTrue);
      expect(equality.equals(list, null), isFalse);
      expect(equality.equals(null, list), isFalse);
      expect(equality.equals([], []), isTrue);
    });

    test('compares length and ordered elements', () {
      expect(equality.equals([1], [1, 2]), isFalse);
      expect(equality.equals([1, 2], [2, 1]), isFalse);
      expect(equality.equals([1, 2], [1, 3]), isFalse);
      expect(equality.equals([1, 2], [1, 2]), isTrue);
    });

    test('compares nested lists and maps deeply', () {
      expect(
        equality.equals(
          [
            {
              'items': [1, 2],
            },
          ],
          [
            {
              'items': [1, 2],
            },
          ],
        ),
        isTrue,
      );
      expect(
        equality.equals(
          [
            {
              'items': [1, 2],
            },
          ],
          [
            {
              'items': [2, 1],
            },
          ],
        ),
        isFalse,
      );
      expect(
        equality.equals(
          [
            [1],
          ],
          [
            {'0': 1},
          ],
        ),
        isFalse,
      );
    });
  });

  group('ListEquality.hash', () {
    const equality = ListEquality<Object?>();

    test('hashes null and non-list values without changing them', () {
      expect(equality.hash(null), 0);
      expect(equality.hash('value'), 'value'.hashCode);
    });

    test('hashes list elements recursively in order', () {
      expect(equality.hash([]), Object.hashAll(<Object?>[]));
      expect(equality.hash([1, 2]), Object.hashAll([1.hashCode, 2.hashCode]));
      expect(
        equality.hash([
          [1],
          {
            'key': [2],
          },
        ]),
        Object.hashAll([
          Object.hashAll([1.hashCode]),
          Object.hashAllUnordered([
            Object.hash('key'.hashCode, Object.hashAll([2.hashCode])),
          ]),
        ]),
      );
      expect(
        equality.hash([
          [1],
        ]),
        equality.hash([
          [1],
        ]),
      );
    });
  });

  group('MapEquality.equals', () {
    const equality = MapEquality<Object?, Object?>();

    test('handles identity, nulls, and empty maps', () {
      final map = <Object?, Object?>{'a': 1};
      expect(equality.equals(map, map), isTrue);
      expect(equality.equals(null, null), isTrue);
      expect(equality.equals(map, null), isFalse);
      expect(equality.equals(null, map), isFalse);
      expect(equality.equals({}, {}), isTrue);
    });

    test('compares length, keys, and values independent of key order', () {
      expect(equality.equals({'a': 1}, {'a': 1, 'b': 2}), isFalse);
      expect(equality.equals({'a': 1}, {'b': 1}), isFalse);
      expect(equality.equals({'a': 1}, {'a': 2}), isFalse);
      expect(equality.equals({'a': 1, 'b': 2}, {'b': 2, 'a': 1}), isTrue);
    });

    test('distinguishes a missing key from a present null value', () {
      expect(equality.equals({'a': null}, {}), isFalse);
      expect(equality.equals({'a': null}, {'a': null}), isTrue);
    });

    test('compares nested lists and maps deeply', () {
      expect(
        equality.equals(
          {
            'a': [
              1,
              {'b': 2},
            ],
          },
          {
            'a': [
              1,
              {'b': 2},
            ],
          },
        ),
        isTrue,
      );
      expect(
        equality.equals(
          {
            'a': [
              1,
              {'b': 2},
            ],
          },
          {
            'a': [
              1,
              {'b': 3},
            ],
          },
        ),
        isFalse,
      );
    });
  });

  group('MapEquality.hash', () {
    const equality = MapEquality<Object?, Object?>();

    test('hashes null and non-map values without changing them', () {
      expect(equality.hash(null), 0);
      expect(equality.hash('value'), 'value'.hashCode);
    });

    test('hashes entries recursively without depending on key order', () {
      expect(equality.hash({}), Object.hashAllUnordered(<Object?>[]));
      expect(
        equality.hash({'a': 1, 'b': 2}),
        Object.hashAllUnordered([
          Object.hash('a'.hashCode, 1.hashCode),
          Object.hash('b'.hashCode, 2.hashCode),
        ]),
      );
      expect(
        equality.hash({
          'a': [1],
        }),
        Object.hashAllUnordered([
          Object.hash('a'.hashCode, Object.hashAll([1.hashCode])),
        ]),
      );
      expect(equality.hash({'a': 1, 'b': 2}), equality.hash({'b': 2, 'a': 1}));
    });
  });

  group('zorphyCollectionEquals', () {
    test('preserves identity and scalar fallback behavior', () {
      final value = Object();
      expect(zorphyCollectionEquals(value, value), isTrue);
      expect(zorphyCollectionEquals(null, null), isTrue);
      expect(zorphyCollectionEquals(null, 0), isFalse);
      expect(zorphyCollectionEquals('same', 'same'), isTrue);
      expect(zorphyCollectionEquals('same', 'other'), isFalse);
      expect(zorphyCollectionEquals([1], {1}), isFalse);
    });

    test('lists remain ordered and shallow', () {
      expect(zorphyCollectionEquals([1, 2], [1, 2]), isTrue);
      expect(zorphyCollectionEquals([1, 2], [2, 1]), isFalse);
      expect(zorphyCollectionEquals([1], [1, 2]), isFalse);
      expect(
        zorphyCollectionEquals(
          [
            [1],
          ],
          [
            [1],
          ],
        ),
        isFalse,
      );
    });

    test('sets compare membership and length', () {
      expect(zorphyCollectionEquals({1, 2}, {2, 1}), isTrue);
      expect(zorphyCollectionEquals({1, 2}, {1, 3}), isFalse);
      expect(zorphyCollectionEquals({1, 2}, {1}), isFalse);
    });

    test('maps compare keys and values and remain shallow', () {
      expect(zorphyCollectionEquals({'a': 1}, {'a': 1}), isTrue);
      expect(zorphyCollectionEquals({'a': 1}, {'a': 2}), isFalse);
      expect(zorphyCollectionEquals({'a': 1}, {'b': 1}), isFalse);
      expect(zorphyCollectionEquals({'a': 1}, {'a': 1, 'b': 2}), isFalse);
      expect(zorphyCollectionEquals({'a': null}, {}), isFalse);
      expect(
        zorphyCollectionEquals(
          {
            'a': [1],
          },
          {
            'a': [1],
          },
        ),
        isFalse,
      );
    });
  });

  group('zorphyCollectionHash', () {
    test('preserves scalar and null hashes', () {
      expect(zorphyCollectionHash(null), null.hashCode);
      expect(zorphyCollectionHash('value'), 'value'.hashCode);
    });

    test('hashes lists in order', () {
      expect(zorphyCollectionHash([1, 2]), Object.hashAll([1, 2]));
      expect(zorphyCollectionHash([1, 2]), isNot(zorphyCollectionHash([2, 1])));
    });

    test('hashes sets by summed element hashes', () {
      expect(zorphyCollectionHash({1, 2}), 1.hashCode + 2.hashCode);
      expect(zorphyCollectionHash({1, 2}), zorphyCollectionHash({2, 1}));
    });

    test('hashes maps by summed key/value entry hashes', () {
      expect(
        zorphyCollectionHash({'a': 1, 'b': 2}),
        Object.hash('a', 1) + Object.hash('b', 2),
      );
      expect(
        zorphyCollectionHash({'a': 1, 'b': 2}),
        zorphyCollectionHash({'b': 2, 'a': 1}),
      );
    });
  });

  group('ZorphyCollections', () {
    test('static helpers match the top-level functions', () {
      expect(
        ZorphyCollections.equals(
          [
            1,
            [2],
          ],
          [
            1,
            [2],
          ],
        ),
        isFalse,
      );
      expect(ZorphyCollections.equals({'a': 1}, {'a': 1}), isTrue);
      expect(ZorphyCollections.hash([1, 2]), zorphyCollectionHash([1, 2]));
      expect(ZorphyCollections.hash({'a': 1}), zorphyCollectionHash({'a': 1}));
    });

    test('preserves fallback argument order for asymmetric equality', () {
      final left = _AsymmetricEquality();
      final right = Object();

      expect(ZorphyCollections.equals(left, right), isTrue);
      expect(ZorphyCollections.equals(right, left), isFalse);
    });
  });
}

final class _AsymmetricEquality {
  @override
  bool operator ==(Object other) => true;

  @override
  int get hashCode => 0;
}
