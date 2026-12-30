import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

/// Regression tests for issue #1443: `ListReplaceAll.==` is deep while its
/// `hashCode` was shallow, and the patch deltas inherit that inconsistency
/// through their ops.
void main() {
  group('ListReplaceAll hash/equals consistency', () {
    test('equal nested lists with distinct instances hash equally', () {
      final a = ListReplaceAll<List<int>>(<List<int>>[
        <int>[1],
      ]);
      final b = ListReplaceAll<List<int>>(<List<int>>[
        <int>[1],
      ]);
      expect(a, equals(b)); // the deep equality already holds
      expect(a.hashCode, b.hashCode); // was: shallow Object.hashAll(items)
    });

    test(
      'nested list/map parity across ListPatchOp, MapPatchOp and the deltas',
      () {
        final listOpA = ListReplaceAll<Object?>(<Object?>[
          <int>[1],
          <String, Object?>{'k': 1},
        ]);
        final listOpB = ListReplaceAll<Object?>(<Object?>[
          <int>[1],
          <String, Object?>{'k': 1},
        ]);
        expect(listOpA, equals(listOpB));
        expect(listOpA.hashCode, listOpB.hashCode);

        final mapOpA = MapReplaceAll<String, Object?>(<String, Object?>{
          'x': <int>[1],
        });
        final mapOpB = MapReplaceAll<String, Object?>(<String, Object?>{
          'x': <int>[1],
        });
        expect(mapOpA, equals(mapOpB));
        expect(mapOpA.hashCode, mapOpB.hashCode);

        final listDeltaA = ListPatchDelta<Object?>([listOpA]);
        final listDeltaB = ListPatchDelta<Object?>([listOpB]);
        expect(listDeltaA, equals(listDeltaB));
        expect(listDeltaA.hashCode, listDeltaB.hashCode);

        final mapDeltaA = MapPatchDelta<String, Object?>([mapOpA]);
        final mapDeltaB = MapPatchDelta<String, Object?>([mapOpB]);
        expect(mapDeltaA, equals(mapDeltaB));
        expect(mapDeltaA.hashCode, mapDeltaB.hashCode);
      },
    );
  });

  // Issue #1563 (G16): the element-level ops must compare carried elements by
  // deep equality, like their ListReplaceAll/MapReplaceAll siblings. Two
  // distinct instances with equal contents stand in for wire-round-tripped
  // values, so a shallow identity comparison shows up as a failure. Explicit
  // `==` (not the `equals` matcher, which could mask the operator) is asserted.
  group(
    'element-level ops compare carried values by deep equality (#1563)',
    () {
      test(
        'ListAppend: two distinct [1] elements are equal, hashCode matches',
        () {
          final a = ListAppend<List<int>>(<int>[1]);
          final b = ListAppend<List<int>>(<int>[1]);
          expect(a == b, isTrue); // was: false — shallow == on the element
          expect(b == a, isTrue);
          expect(
            a.hashCode,
            b.hashCode,
          ); // was: different — shallow element hash
        },
      );

      test('ListUpdateAt: index + deep-equal element', () {
        final a = ListUpdateAt<List<int>>(0, <int>[1]);
        final b = ListUpdateAt<List<int>>(0, <int>[1]);
        expect(a == b, isTrue);
        expect(a.hashCode, b.hashCode);
        expect(a == ListUpdateAt<List<int>>(1, <int>[1]), isFalse); // index
      });

      test('ListUpsert: index, key and deep-equal value', () {
        final a = ListUpsert<List<int>>(0, <int>[1]);
        final b = ListUpsert<List<int>>(0, <int>[1]);
        expect(a == b, isTrue);
        expect(a.hashCode, b.hashCode);
        expect(
          a == ListUpsert<List<int>>(0, <int>[1], key: 'k'),
          isFalse,
        ); // key
      });

      test('nested depth: element is a list containing a list', () {
        final a = ListAppend<List<List<int>>>(<List<int>>[
          <int>[1],
        ]);
        final b = ListAppend<List<List<int>>>(<List<int>>[
          <int>[1],
        ]);
        expect(a == b, isTrue);
        expect(a.hashCode, b.hashCode);
      });

      // Review round (PR #1617): a carried cyclic value whose path-sensitive
      // deep hash differs from its depth-shifted twin must not compare equal —
      // `==` and `hashCode` stay consistent on the ops that carry it.
      test('cyclic element: a depth-shifted twin stays unequal', () {
        final cycle = <Object?>[];
        cycle.add(cycle);
        cycle.add(0);
        final copy = List<Object?>.of(cycle);
        final a = ListAppend<List<Object?>>(cycle);
        final b = ListAppend<List<Object?>>(copy);
        expect(a.hashCode, isNot(b.hashCode));
        expect(a == b, isFalse); // was: true with differing hashCode
        expect(b == a, isFalse);
        // An isomorphic cycle with the same shape still compares equal.
        final twin = <Object?>[];
        twin.add(twin);
        twin.add(0);
        final c = ListAppend<List<Object?>>(twin);
        expect(a == c, isTrue);
        expect(a.hashCode, c.hashCode);
      });

      test('ListUpdateAt: cyclic element stays hash-consistent', () {
        final cycle = <Object?>[];
        cycle.add(cycle);
        cycle.add(0);
        final copy = List<Object?>.of(cycle);
        final a = ListUpdateAt<List<Object?>>(0, cycle);
        final b = ListUpdateAt<List<Object?>>(0, copy);
        expect(a.hashCode, isNot(b.hashCode));
        expect(a == b, isFalse); // was: true with differing hashCode
        expect(b == a, isFalse);
      });

      test('ListUpsert: cyclic value stays hash-consistent', () {
        final cycle = <Object?>[];
        cycle.add(cycle);
        cycle.add(0);
        final copy = List<Object?>.of(cycle);
        final a = ListUpsert<List<Object?>>(0, cycle);
        final b = ListUpsert<List<Object?>>(0, copy);
        expect(a.hashCode, isNot(b.hashCode));
        expect(a == b, isFalse); // was: true with differing hashCode
        expect(b == a, isFalse);
      });

      test('negative control: deeply unequal elements are not equal', () {
        expect(
          ListAppend<List<int>>(<int>[1]) == ListAppend<List<int>>(<int>[2]),
          isFalse,
        );
        expect(
          ListUpdateAt<List<int>>(0, <int>[1]) ==
              ListUpdateAt<List<int>>(0, <int>[2]),
          isFalse,
        );
        expect(
          ListUpsert<List<int>>(0, <int>[1]) ==
              ListUpsert<List<int>>(0, <int>[2]),
          isFalse,
        );
      });
    },
  );
}
