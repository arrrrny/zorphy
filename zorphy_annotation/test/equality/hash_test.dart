import 'dart:isolate';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

void main() {
  group('ZorphyCollections.hash (hash.dart engine)', () {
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

    test('sets that collide under integer addition hash differently', () {
      // {1, 2, 3} and {6} both fold to 6 under the old `+` combining;
      // Object.hashAllUnordered separates them.
      expect(zorphyCollectionHash({1, 2, 3}), isNot(zorphyCollectionHash({6})));
    });

    test('pair map (key, value) hashes are pairing-sensitive (#1573)', () {
      expect(
        ZorphyCollections.hash({1: 2, 3: 4}),
        isNot(ZorphyCollections.hash({1: 4, 3: 2})),
      );
      expect(
        ZorphyCollections.hash({1: 2, 3: 4}),
        isNot(ZorphyCollections.hash({2: 1, 4: 3})),
      );
    });

    test('hashing a shared-subtree DAG completes in bounded time (finding C)', () async {
      var shared = <Object?>[1, 2, 3];
      for (var i = 0; i < 30; i++) {
        shared = <Object?>[shared, shared]; // shared node, two parents: a DAG
      }
      // Without the clean-subtree memo this is exponential (2^30 node visits).
      final h1 = await Isolate.run(() => ZorphyCollections.hash(shared))
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () => fail(
              'hashing the shared-subtree DAG did not '
              'complete within 15s — exponential, clean-subtree memo missing',
            ),
          );
      final h2 = await Isolate.run(() => ZorphyCollections.hash(shared))
          .timeout(const Duration(seconds: 15));
      expect(h1, h2, reason: 'hash must be deterministic');
    });
  });

  group('ZorphyCollections cycle hashing (hash.dart cycle-wrap detector)', () {
    test('mutual cycles hash equal for isomorphic cycles', () {
      final a = <Object?>[];
      final b = <Object?>[];
      a.add(b);
      b.add(a);
      final c = <Object?>[];
      final d = <Object?>[];
      c.add(d);
      d.add(c);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(c));
    });

    test('a 1-cycle and a 2-cycle hash differently', () {
      final one = <Object?>[];
      one.add(one); // self-loop: cycle length 1
      final p = <Object?>[];
      final q = <Object?>[];
      p.add(q);
      q.add(p); // mutual cycle: length 2
      expect(ZorphyCollections.hash(one), isNot(ZorphyCollections.hash(p)));
    });

    test(
      'a depth-shifted twin of a cycle hashes differently (path-sensitive)',
      () {
        final c = <Object?>[];
        c.add(c);
        c.add(0);
        final copy = List<Object?>.of(c);
        expect(ZorphyCollections.hash(c), isNot(ZorphyCollections.hash(copy)));
        // An isomorphic cycle with the same shape still agrees.
        final twin = <Object?>[];
        twin.add(twin);
        twin.add(0);
        expect(ZorphyCollections.hash(c), ZorphyCollections.hash(twin));
      },
    );

    test('a 1-cycle wrapped in a list hashes equal to the cycle', () {
      final a = <Object?>[];
      a.add(a); // 1-cycle
      final c = <Object?>[];
      c.add(c); // isomorphic 1-cycle
      final b = <Object?>[c]; // the cycle wrapped in a list
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
      final b2 = <Object?>[b];
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b2));
      final p = <Object?>[];
      final q = <Object?>[];
      p.add(q);
      q.add(p);
      expect(ZorphyCollections.hash(a), isNot(ZorphyCollections.hash(p)));
    });
  });
}
