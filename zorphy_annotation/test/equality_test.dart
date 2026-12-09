import 'dart:convert';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

void main() {
  group('zorphyCollectionEquals', () {
    test('identity and scalar equality are preserved', () {
      final scalar = Object();
      expect(zorphyCollectionEquals(scalar, scalar), isTrue);
      expect(zorphyCollectionEquals('same', 'same'), isTrue);
      expect(zorphyCollectionEquals('same', 'different'), isFalse);
    });

    test('lists compare by ordered element equality', () {
      expect(zorphyCollectionEquals([1, 2], [1, 2]), isTrue);
      expect(zorphyCollectionEquals([1, 2], [2, 1]), isFalse);
      expect(zorphyCollectionEquals([1], [1, 2]), isFalse);
    });

    test('sets compare without iteration-order dependence', () {
      expect(zorphyCollectionEquals({1, 2}, {2, 1}), isTrue);
      expect(zorphyCollectionEquals({1, 2}, {1, 3}), isFalse);
    });

    test('maps compare keys and values', () {
      expect(zorphyCollectionEquals({'a': 1}, {'a': 1}), isTrue);
      expect(zorphyCollectionEquals({'a': 1}, {'a': 2}), isFalse);
      expect(zorphyCollectionEquals({'a': 1}, {'b': 1}), isFalse);
    });

    test('nested collections keep shallow identity semantics', () {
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
  });

  group('zorphyCollectionHash', () {
    test('equal lists have equal ordered hashes', () {
      expect(zorphyCollectionHash([1, 2]), zorphyCollectionHash([1, 2]));
      expect(zorphyCollectionHash([1, 2]), isNot(zorphyCollectionHash([2, 1])));
    });

    test('equal sets and maps hash independently of iteration order', () {
      expect(zorphyCollectionHash({1, 2}), zorphyCollectionHash({2, 1}));
      expect(
        zorphyCollectionHash({'a': 1, 'b': 2}),
        zorphyCollectionHash({'b': 2, 'a': 1}),
      );
    });

    test('scalars retain their hashCode', () {
      expect(zorphyCollectionHash('value'), 'value'.hashCode);
    });
  });

  // The pair generated `==`/`hashCode` call. Unlike the shallow patch-diff
  // pair above, this one is the DEEP contract: a snapshotted collection and a
  // collection a wire codec rebuilds are fresh instances at EVERY level, so a
  // nested list or map must compare by content. Getting this wrong made a
  // record with a `Map<String, Object?>` payload print identically and
  // compare unequal after a JSON round trip (zuraffa_codegen#145).
  group('ZorphyCollections.equals', () {
    test('nested maps compare by content, not by instance', () {
      final a = <String, Object?>{
        'ok': true,
        'value': <String, Object?>{'receipt': 'r1'},
      };
      final b = <String, Object?>{
        'ok': true,
        'value': <String, Object?>{'receipt': 'r1'},
      };
      expect(identical(a['value'], b['value']), isFalse);
      expect(ZorphyCollections.equals(a, b), isTrue);
    });

    test('a JSON transport hop does not change the verdict', () {
      final payload = <String, Object?>{
        'ok': true,
        'value': <String, Object?>{
          'receipt': 'r1',
          'lines': <Object?>[
            <String, Object?>{'sku': 'a', 'qty': 1},
          ],
        },
      };
      final roundTripped =
          jsonDecode(jsonEncode(payload)) as Map<String, Object?>;
      expect(ZorphyCollections.equals(payload, roundTripped), isTrue);
      expect(
        ZorphyCollections.hash(payload),
        ZorphyCollections.hash(roundTripped),
      );
    });

    test('lists of maps and maps of lists compare by content', () {
      expect(
        ZorphyCollections.equals(
          <Object?>[
            <String, Object?>{'k': 1},
          ],
          <Object?>[
            <String, Object?>{'k': 1},
          ],
        ),
        isTrue,
      );
      expect(
        ZorphyCollections.equals(
          <String, Object?>{
            'rows': <Object?>[1, 2],
          },
          <String, Object?>{
            'rows': <Object?>[1, 2],
          },
        ),
        isTrue,
      );
    });

    test('a difference buried in a nested value is still detected', () {
      expect(
        ZorphyCollections.equals(
          <String, Object?>{
            'value': <String, Object?>{'receipt': 'r1'},
          },
          <String, Object?>{
            'value': <String, Object?>{'receipt': 'r2'},
          },
        ),
        isFalse,
      );
      expect(
        ZorphyCollections.equals(
          <Object?>[
            <String, Object?>{'k': 1},
          ],
          <Object?>[
            <String, Object?>{'k': 1, 'extra': 2},
          ],
        ),
        isFalse,
      );
      expect(
        ZorphyCollections.equals(
          <String, Object?>{
            'rows': <Object?>[1],
          },
          <String, Object?>{
            'rows': <Object?>[1, 2],
          },
        ),
        isFalse,
      );
    });

    test('scalars still compare by value and sets stay unordered', () {
      expect(ZorphyCollections.equals('same', 'same'), isTrue);
      expect(ZorphyCollections.equals('same', 'different'), isFalse);
      expect(ZorphyCollections.equals(null, null), isTrue);
      expect(ZorphyCollections.equals({1, 2}, {2, 1}), isTrue);
    });

    test(
      'a set element is matched at most once (no greedy false positive)',
      () {
        // Two identity-distinct nested collections with equal contents can
        // coexist in a Set (a wire codec rebuilds them). Both `a` elements
        // deep-equal only `b[0]`; `b[1]` has no partner, so the sets are NOT
        // equal. A bare first-match scan would report true here.
        final x1 = <String, Object?>{'receipt': 'r1'};
        final x2 = <String, Object?>{'receipt': 'r1'};
        final y1 = <String, Object?>{'receipt': 'r1'};
        final y2 = <String, Object?>{'receipt': 'r2'};
        final a = <Object?>{x1, x2};
        final b = <Object?>{y1, y2};
        expect(ZorphyCollections.equals(a, b), isFalse);
        // The verdict is symmetric in its arguments.
        expect(ZorphyCollections.equals(b, a), isFalse);
      },
    );

    test('equal rebuilt sets compare equal in either argument order', () {
      final a = <Object?>{
        <String, Object?>{'receipt': 'r1'},
        <String, Object?>{'receipt': 'r2'},
      };
      final b = <Object?>{
        <String, Object?>{'receipt': 'r2'},
        <String, Object?>{'receipt': 'r1'},
      };
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });

    test('a fast-path match is consumed, not reused by a deep scan', () {
      // `shared` is in both sets, so the exact-match fast path claims it
      // first. The second left member deep-equals it too; reusing the same
      // right member would report equal while `b`'s other member is unpaired
      // (and the unordered deep hashes disagree).
      final shared = <Object?>[7];
      final a = <Object?>{
        shared,
        <Object?>[7],
      };
      final b = <Object?>{
        shared,
        <Object?>[9],
      };
      expect(ZorphyCollections.equals(a, b), isFalse);
      expect(ZorphyCollections.equals(b, a), isFalse);
      expect(ZorphyCollections.hash(a), isNot(ZorphyCollections.hash(b)));
    });

    test('a consumed exact match still leaves real partners matchable', () {
      final shared = <Object?>[7];
      final a = <Object?>{
        shared,
        <Object?>[7],
      };
      final b = <Object?>{
        shared,
        <Object?>[7],
      };
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });
  });

  group('ZorphyCollections.hash agrees with equals', () {
    test('equal nested values hash equal', () {
      expect(
        ZorphyCollections.hash(<String, Object?>{
          'value': <String, Object?>{'receipt': 'r1'},
        }),
        ZorphyCollections.hash(<String, Object?>{
          'value': <String, Object?>{'receipt': 'r1'},
        }),
      );
      expect(
        ZorphyCollections.hash(<Object?>[
          <String, Object?>{'k': 1},
        ]),
        ZorphyCollections.hash(<Object?>[
          <String, Object?>{'k': 1},
        ]),
      );
    });

    test('map hashing is independent of key order, list hashing is not', () {
      expect(
        ZorphyCollections.hash(<String, Object?>{'a': 1, 'b': 2}),
        ZorphyCollections.hash(<String, Object?>{'b': 2, 'a': 1}),
      );
      expect(
        ZorphyCollections.hash(<Object?>[1, 2]),
        isNot(ZorphyCollections.hash(<Object?>[2, 1])),
      );
    });

    test('a changed nested value changes the hash', () {
      expect(
        ZorphyCollections.hash(<String, Object?>{
          'value': <String, Object?>{'receipt': 'r1'},
        }),
        isNot(
          ZorphyCollections.hash(<String, Object?>{
            'value': <String, Object?>{'receipt': 'r2'},
          }),
        ),
      );
    });
  });
}
