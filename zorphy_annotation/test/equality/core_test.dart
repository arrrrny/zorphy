import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

void main() {
  group('ZorphyCollections.equals deep semantics (core.dart)', () {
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
        final x1 = <String, Object?>{'receipt': 'r1'};
        final x2 = <String, Object?>{'receipt': 'r1'};
        final y1 = <String, Object?>{'receipt': 'r1'};
        final y2 = <String, Object?>{'receipt': 'r2'};
        final a = <Object?>{x1, x2};
        final b = <Object?>{y1, y2};
        expect(ZorphyCollections.equals(a, b), isFalse);
        expect(ZorphyCollections.equals(b, a), isFalse);
      },
    );

    test('a spent exact index still falls through to its deep partner', () {
      final shared = <String, Object?>{'receipt': 'r1'};
      final copy = <String, Object?>{'receipt': 'r1'};
      final twin = <String, Object?>{'receipt': 'r1'};
      final a = <Object?>{copy, shared};
      final b = <Object?>{shared, twin};
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });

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
    });
  });

  group('ZorphyCollections cycle guards (core.dart)', () {
    test('a self-referential list compares without stack overflow', () {
      final a = <Object?>[];
      a.add(a);
      final b = <Object?>[];
      b.add(b);
      expect(ZorphyCollections.equals(a, b), isTrue);
    });

    test('mutual cycles compare', () {
      final a = <Object?>[];
      final b = <Object?>[];
      a.add(b);
      b.add(a);
      final c = <Object?>[];
      final d = <Object?>[];
      c.add(d);
      d.add(c);
      expect(ZorphyCollections.equals(a, c), isTrue);
      expect(ZorphyCollections.equals(c, a), isTrue);
    });

    test('a 1-cycle is not equal to a 2-cycle', () {
      final one = <Object?>[];
      one.add(one); // self-loop: cycle length 1
      final p = <Object?>[];
      final q = <Object?>[];
      p.add(q);
      q.add(p); // mutual cycle: length 2
      expect(ZorphyCollections.equals(one, p), isFalse);
      expect(ZorphyCollections.equals(p, one), isFalse);
    });

    test('a cyclic structure is not equal to an acyclic one', () {
      final cyclic = <Object?>[];
      cyclic.add(cyclic);
      expect(ZorphyCollections.equals(cyclic, <Object?>[<Object?>[]]), isFalse);
      expect(ZorphyCollections.equals(<Object?>[<Object?>[]], cyclic), isFalse);
    });

    test('nesting deeper than zorphyWireMaxDepth does not stack overflow', () {
      var a = <Object?>[];
      for (var i = 0; i < 100000; i++) {
        a = <Object?>[a];
      }
      var b = <Object?>[];
      for (var i = 0; i < 100000; i++) {
        b = <Object?>[b];
      }
      expect(() => ZorphyCollections.equals(a, b), returnsNormally);
      expect(ZorphyCollections.equals(a, a), isTrue); // identical
    });
  });

  group('ZorphyCollections.equals deep map keys (#1551)', () {
    test('a collection key is not confused with a scalar key', () {
      final a = <Object?, Object?>{1: 'int'};
      final b = <Object?, Object?>{
        [1]: 'int',
      };
      expect(ZorphyCollections.equals(a, b), isFalse);
      expect(ZorphyCollections.equals(b, a), isFalse);
    });

    test('maps with list keys compare equal when the keys deep-equal', () {
      final a = <List<int>, String>{
        [1]: 'a',
      };
      final b = <List<int>, String>{
        [1]: 'a',
      };
      expect(identical(a.keys.first, b.keys.first), isFalse);
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
    });
  });
}
