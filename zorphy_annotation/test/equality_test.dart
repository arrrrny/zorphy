import 'dart:convert';
import 'dart:isolate';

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

    test(
      'a == fast-path match is consumed too, so it cannot be claimed twice',
      () {
        // A `Set` compares by `==`/`hashCode`, and for a nested collection that
        // is IDENTITY — so the very same nested instance can sit in both sets
        // while an identity-distinct copy of its contents sits beside it in
        // `a`. The `contains` fast path used to satisfy that instance without
        // marking it used, and the copy then claimed it a second time: `a`
        // looks equal to `b` while `b`'s other member has no partner at all.
        final shared = <String, Object?>{'receipt': 'r1'};
        final copy = <String, Object?>{'receipt': 'r1'};
        final other = <String, Object?>{'receipt': 'r2'};
        final a = <Object?>{shared, copy};
        final b = <Object?>{shared, other};
        expect(ZorphyCollections.equals(a, b), isFalse);
        // ... and the verdict stays symmetric in its arguments.
        expect(ZorphyCollections.equals(b, a), isFalse);
      },
    );

    test('a spent exact index falls through instead of being re-claimed', () {
      // The fast path's OTHER outcome: the copy is iterated FIRST, so it
      // deep-claims `shared`'s index, and the identical `shared` then arrives
      // with its own index already spent. Falling through to the deep scan is
      // what keeps `b`'s `other` from going unmatched — a guard that
      // short-circuits on `exact != null` alone answers `true` here, which is
      // the same false positive this comparison exists to rule out.
      final shared = <String, Object?>{'receipt': 'r1'};
      final copy = <String, Object?>{'receipt': 'r1'};
      final other = <String, Object?>{'receipt': 'r2'};
      final a = <Object?>{copy, shared}; // the copy spends `shared`'s index
      final b = <Object?>{shared, other};
      expect(ZorphyCollections.equals(a, b), isFalse);
      // ... and the verdict stays symmetric in its arguments.
      expect(ZorphyCollections.equals(b, a), isFalse);
    });

    test('a spent exact index still falls through to its deep partner', () {
      // The fall-through's TRUE outcome: `shared`'s index is spent, but a
      // different deep-equal member of `b` is still free, so the scan has to
      // find `twin` rather than give up on the spent index.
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

  group('ZorphyCollections cycle guards', () {
    test(
      'a self-referential list compares and hashes without stack overflow',
      () {
        final a = <Object?>[];
        a.add(a);
        final b = <Object?>[];
        b.add(b);
        expect(ZorphyCollections.equals(a, b), isTrue);
        expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
      },
    );

    test(
      'a self-referential map compares and hashes without stack overflow',
      () {
        final a = <String, Object?>{};
        a['self'] = a;
        final b = <String, Object?>{};
        b['self'] = b;
        expect(ZorphyCollections.equals(a, b), isTrue);
        expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
      },
    );

    test(
      'a self-referential set compares and hashes without stack overflow',
      () {
        final a = <Object?>{};
        a.add(a);
        final b = <Object?>{};
        b.add(b);
        expect(ZorphyCollections.equals(a, b), isTrue);
        expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
      },
    );

    test('mutual cycles compare and hash', () {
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
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(c));
    });

    test('a 1-cycle is not equal to a 2-cycle, and their hashes differ', () {
      final one = <Object?>[];
      one.add(one); // self-loop: cycle length 1
      final p = <Object?>[];
      final q = <Object?>[];
      p.add(q);
      q.add(p); // mutual cycle: length 2
      // The pair-assumption used to close this as equal while the hashes
      // differed (equals/hashCode contract violation). Equal cycle lengths
      // stay equal; differing lengths must not.
      expect(ZorphyCollections.equals(one, p), isFalse);
      expect(ZorphyCollections.equals(p, one), isFalse);
      expect(ZorphyCollections.hash(one), isNot(ZorphyCollections.hash(p)));
    });

    test(
      'equals is hash-gated: a cyclic value and its depth-shifted twin differ',
      () {
        // `c` is a self-loop with a trailing scalar; `copy` repeats the same
        // elements but reaches `c` one level down. They share one infinite
        // unfolding, so the coinductive comparison used to close them equal
        // while the path-sensitive hashes differed — breaking
        // `a == b => a.hashCode == b.hashCode` for every op that carries the
        // value (review finding, PR #1617).
        final c = <Object?>[];
        c.add(c);
        c.add(0);
        final copy = List<Object?>.of(c);
        expect(ZorphyCollections.hash(c), isNot(ZorphyCollections.hash(copy)));
        expect(ZorphyCollections.equals(c, copy), isFalse);
        expect(ZorphyCollections.equals(copy, c), isFalse);
        // An isomorphic cycle with the same shape still agrees on both.
        final twin = <Object?>[];
        twin.add(twin);
        twin.add(0);
        expect(ZorphyCollections.equals(c, twin), isTrue);
        expect(ZorphyCollections.hash(c), ZorphyCollections.hash(twin));
      },
    );

    test(
      'equals is hash-gated: a single-element wrapper around a 2-cycle differs',
      () {
        final p = <Object?>[];
        final q = <Object?>[];
        p.add(q);
        q.add(p);
        final wrapped = <Object?>[p];
        expect(
          ZorphyCollections.hash(wrapped),
          isNot(ZorphyCollections.hash(p)),
        );
        expect(ZorphyCollections.equals(wrapped, p), isFalse);
        expect(ZorphyCollections.equals(p, wrapped), isFalse);
        // The same 2-cycle shape still compares equal to an isomorphic one.
        final p2 = <Object?>[];
        final q2 = <Object?>[];
        p2.add(q2);
        q2.add(p2);
        expect(ZorphyCollections.equals(p, p2), isTrue);
        expect(ZorphyCollections.hash(p), ZorphyCollections.hash(p2));
      },
    );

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
      // The depth guard answers at zorphyWireMaxDepth instead of recursing
      // to the stack limit; the verdict at the cap is a documented safe
      // degradation, and the assertion here is the no-crash guarantee.
      expect(() => ZorphyCollections.equals(a, b), returnsNormally);
      expect(() => ZorphyCollections.hash(a), returnsNormally);
      expect(ZorphyCollections.equals(a, a), isTrue); // identical
    });
  });

  group('zorphyCollectionHash collision', () {
    test('sets that collide under integer addition hash differently', () {
      // {1, 2, 3} and {6} both fold to 6 under the old `+` combining in
      // zorphyCollectionHash; Object.hashAllUnordered separates them.
      expect(zorphyCollectionHash({1, 2, 3}), isNot(zorphyCollectionHash({6})));
    });
  });

  group('coderabbit review findings #1467 (A: memo, B: cycle hash wrap, C: DAG memo)', () {
    test('A: cyclic Set equality is symmetric and hash-consistent (finding A repro)', () {
      // a<->b, c<->d, e<->f are three isomorphic 2-cycles; {a,c,b} vs {c,e,d}
      // compared true one way and false the other before the memo fix.
      final a = <Object?>[];
      final b = <Object?>[];
      a.addAll([b, 0]);
      b.add(a);
      final c = <Object?>[];
      final d = <Object?>[];
      c.addAll([d, 1]);
      d.add(c);
      final e = <Object?>[];
      final f = <Object?>[];
      e.addAll([f, 0]);
      f.add(e);
      final left = {a, c, b};
      final right = {c, e, d};
      expect(
        ZorphyCollections.equals(left, right),
        ZorphyCollections.equals(right, left),
        reason: 'cyclic Set equality must be symmetric in its arguments',
      );
      if (ZorphyCollections.equals(left, right)) {
        expect(
          ZorphyCollections.hash(left),
          ZorphyCollections.hash(right),
          reason: 'equals => equal hash',
        );
      }
    });

    test('A: equal Maps with cyclic values in different key orders agree (finding A)', () {
      final a = <Object?>[];
      final b = <Object?>[];
      a.addAll([b, 0]);
      b.add(a);
      final m1 = <String, Object?>{
        'x': a,
        'y': <Object?>[a],
        'z': 'k',
      };
      final m2 = <String, Object?>{
        'z': 'k',
        'y': <Object?>[a],
        'x': a,
      };
      expect(ZorphyCollections.equals(m1, m2), isTrue);
      expect(ZorphyCollections.equals(m2, m1), isTrue);
      expect(ZorphyCollections.hash(m1), ZorphyCollections.hash(m2));
    });

    test(
      'B: a 1-cycle wrapped in a list hashes equal to the cycle (finding B)',
      () {
        final a = <Object?>[];
        a.add(a); // 1-cycle
        final c = <Object?>[];
        c.add(c); // isomorphic 1-cycle
        final b = <Object?>[c]; // the cycle wrapped in a list
        expect(ZorphyCollections.equals(a, b), isTrue);
        expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
        // transitive single-element wrap
        final b2 = <Object?>[b];
        expect(ZorphyCollections.equals(a, b2), isTrue);
        expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b2));
        // a 1-cycle still differs from a 2-cycle (the #1443 contract holds)
        final p = <Object?>[];
        final q = <Object?>[];
        p.add(q);
        q.add(p);
        expect(ZorphyCollections.hash(a), isNot(ZorphyCollections.hash(p)));
      },
    );

    test('C: hashing a shared-subtree DAG completes in bounded time (finding C)', () async {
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

  group('pair map (key, value) hashes (issue #1573)', () {
    test('reordered map entries produce distinct deep hashes', () {
      // Folding the flat [k1, v1, k2, v2] parts into one hashAllUnordered
      // collides maps that differ only by entry pairing (#1573).
      expect(
        ZorphyCollections.hash({1: 2, 3: 4}),
        isNot(ZorphyCollections.hash({1: 4, 3: 2})),
      );
      expect(
        ZorphyCollections.hash({1: 2, 3: 4}),
        isNot(ZorphyCollections.hash({2: 1, 4: 3})),
      );
    });
  });

  group('ZorphyCollections.equals deep map keys (#1551)', () {
    test('maps with list keys compare equal when the keys deep-equal', () {
      // The reported defect: `{[1]: 'a'}` and `{[1]: 'a'}` are different maps
      // (Dart List `==` is identity), so the old shallow `containsKey` said
      // false while `_deepHashValue` hashed both keys deeply and reported
      // equal hashes — an equals/hashCode contract violation.
      final a = <List<int>, String>{
        [1]: 'a',
      };
      final b = <List<int>, String>{
        [1]: 'a',
      };
      expect(identical(a.keys.first, b.keys.first), isFalse);
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });

    test('maps with list keys still distinguish different keys', () {
      final a = <List<int>, String>{
        [1]: 'a',
      };
      final b = <List<int>, String>{
        [1, 2]: 'a',
      };
      expect(ZorphyCollections.equals(a, b), isFalse);
      expect(ZorphyCollections.equals(b, a), isFalse);
    });

    test('maps with map keys compare equal when the keys deep-equal', () {
      final a = <Map<String, int>, String>{
        {'k': 1}: 'v',
      };
      final b = <Map<String, int>, String>{
        {'k': 1}: 'v',
      };
      expect(identical(a.keys.first, b.keys.first), isFalse);
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });

    test('nested collection keys (map keyed by map keyed by list)', () {
      final a = <Map<List<int>, int>, String>{
        <List<int>, int>{
          [1]: 1,
        }: 'v',
      };
      final b = <Map<List<int>, int>, String>{
        <List<int>, int>{
          [1]: 1,
        }: 'v',
      };
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });

    test('a collection key is not confused with a scalar key', () {
      final a = <Object?, Object?>{1: 'int'};
      final b = <Object?, Object?>{
        [1]: 'int',
      };
      expect(ZorphyCollections.equals(a, b), isFalse);
      expect(ZorphyCollections.equals(b, a), isFalse);
    });

    test('same collection keys with different values differ', () {
      final a = <List<int>, String>{
        [1]: 'a',
      };
      final b = <List<int>, String>{
        [1]: 'b',
      };
      expect(ZorphyCollections.equals(a, b), isFalse);
      expect(ZorphyCollections.equals(b, a), isFalse);
    });

    test('a map mixing scalar and collection keys matches correctly', () {
      final a = <Object?, Object?>{
        'scalar': 1,
        [1, 2]: 'deep',
        3: <int>[3],
      };
      final b = <Object?, Object?>{
        [1, 2]: 'deep',
        3: <int>[3],
        'scalar': 1,
      };
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
      final c = <Object?, Object?>{
        [1, 2]: 'deep',
        3: <int>[3],
        'scalar': 2,
      };
      expect(ZorphyCollections.equals(a, c), isFalse);
    });

    test('scalar-key maps compare and hash correctly (fast path retained)', () {
      final a = <String, int>{'x': 1, 'y': 2};
      final b = <String, int>{'y': 2, 'x': 1};
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
      expect(
        ZorphyCollections.equals(a, <String, int>{'x': 1, 'y': 3}),
        isFalse,
      );
      expect(ZorphyCollections.equals(a, <String, int>{'x': 1}), isFalse);
    });

    test('large scalar-key map compares equal in bounded time (no O(N^2))', () {
      const n = 500;
      final a = <int, String>{};
      final b = <int, String>{};
      for (var i = 0; i < n; i++) {
        a[i] = 'v$i';
      }
      for (var i = n - 1; i >= 0; i--) {
        b[i] = 'v$i'; // same entries, reversed insertion order
      }
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });

    test('duplicate deep-equal distinct keys in swapped order compare equal (regression)', () {
      // Two non-scalar keys that deep-equal but are distinct instances (a
      // codec rebuild can hold both). The consumed-index scan used to take
      // the FIRST free candidate, compare its value, and give up on a value
      // mismatch instead of trying the next free candidate — reporting
      // unequal for maps that are equal (review finding on #1612).
      final k1 = <int>[1];
      final k2 = <int>[1];
      final a = <Object?, Object?>{k1: 'x', k2: 'y'};
      final b = <Object?, Object?>{k2: 'y', k1: 'x'};
      expect(identical(k1, k2), isFalse);
      expect(ZorphyCollections.equals(a, b), isTrue);
      expect(ZorphyCollections.equals(b, a), isTrue);
      expect(ZorphyCollections.hash(a), ZorphyCollections.hash(b));
    });
  });
}
