// Regression tests for #1197: `ListPatchDelta` compares carried elements by
// CONTENT, not identity, so a nested collection rebuilt with the same contents
// is not a change.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ListPatchDelta.diff compares elements deeply (#1197)', () {
    test('a content-equal nested element is not an update', () {
      final previous = <List<int>>[
        <int>[1, 2],
        <int>[3],
      ];
      final next = <List<int>>[
        <int>[1, 2],
        <int>[4],
      ];
      final delta = ListPatchDelta.diff<List<int>>(previous, next);
      expect(delta.ops, hasLength(1), reason: 'only the changed element');
      final op = delta.ops.single;
      expect(op, isA<ListUpdateAt<List<int>>>());
      final update = op as ListUpdateAt<List<int>>;
      expect(update.index, 1);
      expect(update.item, <int>[4]);
    });

    test('a content-equal nested prefix keeps an append granular', () {
      final previous = <List<int>>[
        <int>[1, 2],
      ];
      final next = <List<int>>[
        <int>[1, 2],
        <int>[3],
      ];
      final delta = ListPatchDelta.diff<List<int>>(previous, next);
      expect(delta.ops, hasLength(1));
      expect(delta.ops.single, isA<ListAppend<List<int>>>());
      expect(delta.apply(previous), next);
    });

    test('a content-equal nested prefix keeps a tail removal granular', () {
      final previous = <List<int>>[
        <int>[1, 2],
        <int>[3],
      ];
      final next = <List<int>>[
        <int>[1, 2],
      ];
      final delta = ListPatchDelta.diff<List<int>>(previous, next);
      expect(delta.ops, hasLength(1));
      expect(delta.ops.single, isA<ListRemoveAt<List<int>>>());
      expect(delta.apply(previous), next);
    });

    test('nested maps compare by content too', () {
      final previous = <Map<String, int>>[
        <String, int>{'a': 1},
        <String, int>{'b': 2},
      ];
      final next = <Map<String, int>>[
        <String, int>{'a': 1},
        <String, int>{'b': 3},
      ];
      final delta = ListPatchDelta.diff<Map<String, int>>(previous, next);
      expect(delta.ops, hasLength(1));
      final op = delta.ops.single as ListUpdateAt<Map<String, int>>;
      expect(op.index, 1);
    });

    test('diff is idempotent: re-diffing the applied result is empty', () {
      final previous = <List<int>>[
        <int>[1, 2],
        <int>[3],
      ];
      final next = <List<int>>[
        <int>[1, 2],
        <int>[4, 5],
      ];
      final delta = ListPatchDelta.diff<List<int>>(previous, next);
      expect(delta.apply(previous), next);
      expect(
        ListPatchDelta.diff<List<int>>(next, delta.apply(previous)).isEmpty,
        isTrue,
      );
    });
  });

  group('ListPatchDelta.diffKeyed compares elements deeply (#1197)', () {
    test('an unmoved, content-equal element is not upserted', () {
      final previous = <List<int>>[
        <int>[1, 2],
      ];
      final next = <List<int>>[
        <int>[1, 2],
      ];
      final delta = ListPatchDelta.diffKeyed<List<int>>(
        previous,
        next,
        keyOf: (element) => element.first,
      );
      expect(delta.isEmpty, isTrue);
    });

    test('a genuinely changed element is still upserted', () {
      final previous = <List<int>>[
        <int>[1, 2],
      ];
      final next = <List<int>>[
        <int>[1, 3],
      ];
      final delta = ListPatchDelta.diffKeyed<List<int>>(
        previous,
        next,
        keyOf: (element) => element.first,
      );
      expect(delta.ops, hasLength(1));
      expect(delta.ops.single, isA<ListUpsert<List<int>>>());
    });
  });

  group('concurrent keyed appends do not silently overwrite (#1437)', () {
    // Two deltas derived independently from the same base that each append a
    // new element. Composing them must keep both, and the merge gate must see
    // the collision instead of reporting disjoint element paths.
    test('compose keeps both appended elements', () {
      final d1 = ListPatchDelta.diffKeyed<String>(
        ['x'],
        ['x', 'a'],
        keyOf: (element) => element,
      );
      final d2 = ListPatchDelta.diffKeyed<String>(
        ['x'],
        ['x', 'b'],
        keyOf: (element) => element,
      );
      final composed = d1.compose(d2);
      expect(composed.apply(['x']), [
        'x',
        'a',
        'b',
      ], reason: 'neither appended element may be lost');
    });

    test('the concurrent appends conflict instead of reading disjoint', () {
      final d1 = ListPatchDelta.diffKeyed<String>(
        ['x'],
        ['x', 'a'],
        keyOf: (element) => element,
      );
      final d2 = ListPatchDelta.diffKeyed<String>(
        ['x'],
        ['x', 'b'],
        keyOf: (element) => element,
      );
      expect(
        d1.conflictingPaths(d2),
        isNotEmpty,
        reason: 'two tail appends against one base collide on the list',
      );
    });

    test('an in-place keyed update still reports its element path', () {
      // Elements carry a stable id and a mutable value, so a value change is
      // an in-place upsert keyed by id — not a remove+insert under a new key.
      final ({String id, int v}) a1 = (id: 'a', v: 1);
      final ({String id, int v}) a2 = (id: 'a', v: 2);
      final ({String id, int v}) b1 = (id: 'b', v: 1);
      final ({String id, int v}) b2 = (id: 'b', v: 2);
      final base = <({String id, int v})>[a1, b1];
      final d1 = ListPatchDelta.diffKeyed<({String id, int v})>(base, [
        a2,
        b1,
      ], keyOf: (element) => element.id);
      final d2 = ListPatchDelta.diffKeyed<({String id, int v})>(base, [
        a1,
        b2,
      ], keyOf: (element) => element.id);
      // Each replaces its own element in place by key — disjoint element
      // paths, no conflict, and the fix must not over-report the collection
      // root for these positional replaces.
      expect(d1.changedPaths, <String>{'/a'});
      expect(d2.changedPaths, <String>{'/b'});
      expect(d1.conflictingPaths(d2), isEmpty);
      expect(d1.compose(d2).apply(base), [a2, b2]);
    });
  });
  group('ListPatchDelta operations and wire shape', () {
    test('a non-append structural change replaces all', () {
      final delta = ListPatchDelta.diff<int>(<int>[1, 2], <int>[1, 3, 4]);
      expect(delta.ops, hasLength(1));
      expect(delta.ops.single, isA<ListReplaceAll<int>>());
      expect(delta.apply(<int>[1, 2]), <int>[1, 3, 4]);
    });

    test('content-equal deltas compare equal across instances', () {
      final first = ListPatchDelta<int>(<ListPatchOp<int>>[
        ListPatchOp<int>.append(3),
      ]);
      final second = ListPatchDelta<int>(<ListPatchOp<int>>[
        ListPatchOp<int>.append(3),
      ]);
      expect(identical(first, second), isFalse);
      expect(first == second, isTrue);
      expect(first == first, isTrue);
    });

    test('compose concatenates ops and applies both', () {
      final first = ListPatchDelta<int>(<ListPatchOp<int>>[
        ListPatchOp<int>.append(3),
      ]);
      final second = ListPatchDelta<int>(<ListPatchOp<int>>[
        ListPatchOp<int>.updateAt(0, 9),
      ]);
      final composed = first.compose(second);
      expect(composed.ops, hasLength(2));
      expect(composed.apply(<int>[1, 2]), <int>[9, 2, 3]);
    });

    test('invert restores the original list', () {
      final delta = ListPatchDelta.diff<int>(<int>[1, 2], <int>[1, 3]);
      final inverse = delta.invert(<int>[1, 2]);
      expect(inverse.apply(delta.apply(<int>[1, 2])), <int>[1, 2]);
    });

    test('changedPaths of an updateAt is the element pointer', () {
      final delta = ListPatchDelta<int>(<ListPatchOp<int>>[
        ListPatchOp<int>.updateAt(1, 7),
      ]);
      expect(delta.changedPaths, <String>{'/1'});
    });

    test('toWire carries every op', () {
      final delta = ListPatchDelta<int>(<ListPatchOp<int>>[
        ListPatchOp<int>.append(3),
        ListPatchOp<int>.updateAt(0, 9),
      ]);
      final ops = delta.toWire()['ops'] as List<Object?>;
      expect(ops, hasLength(2));
      expect((ops[0] as Map<String, Object?>)['op'], 'append');
      expect((ops[1] as Map<String, Object?>)['op'], 'updateAt');
    });
  });

  group('ListPatchDelta.diff scans the common prefix once (#1591)', () {
    test('a long common prefix is scanned once, not twice', () {
      const n = 1000;
      const p = 900;
      final previous = <_EqCounter>[for (var i = 0; i < n; i++) _EqCounter(i)];
      final next = <_EqCounter>[for (var i = 0; i < n; i++) _EqCounter(i)];
      next[p] = _EqCounter(1 << 20); // first difference at p
      _EqCounter.calls = 0;
      final delta = ListPatchDelta.diff<_EqCounter>(previous, next);
      final calls = _EqCounter.calls;
      expect(
        calls,
        lessThan(1500),
        reason: 'one prefix scan + one tail scan (O(N)); the old full+prefix+full scan is O(2N+P)',
      );
      expect(delta.ops, hasLength(1));
      expect((delta.ops.single as ListUpdateAt<_EqCounter>).index, p);
    });
  });

  group('ListPatchDelta.apply folds into one working list (#1591)', () {
    test('the fold matches per-op apply for every op kind and does not mutate the target', () {
      final target = <int>[10, 20, 30, 40];
      final ops = <ListPatchOp<int>>[
        ListPatchOp<int>.updateAt(1, 21), // replace index 1
        ListPatchOp<int>.append(50), // append
        ListPatchOp<int>.removeAt(0), // remove index 0
        ListPatchOp<int>.upsert(99, 60), // upsert past end -> append
        ListPatchOp<int>.upsert(2, 25), // upsert in range -> replace
        ListPatchOp<int>.remove(3, key: 'k'), // remove index 3 (positional)
        ListPatchOp<int>.replaceAll(<int>[7, 8, 9]), // replace all
        ListPatchOp<int>.append(100),
      ];
      final delta = ListPatchDelta<int>(ops);

      // Reference: fold the ops one at a time through the unchanged per-op
      // apply — the semantics the working-copy fold must reproduce exactly,
      // including upsert appending past the end vs replacing in range.
      var ref = <int>[...target];
      for (final op in ops) {
        ref = op.apply(ref);
      }

      final result = delta.apply(target);
      expect(result, ref);
      expect(result, isNot(same(target)));
      expect(target, <int>[10, 20, 30, 40]); // target unmutated
    });
  });
}

// --- helper for the #1591 prefix-scan test ---

/// Counts == invocations so a test can assert an algorithm's order without
/// timing: the old diff scans the full list plus the prefix twice; the O(N) fix
/// scans each position once. Stable hashCode (id) keeps the elements usable.
class _EqCounter {
  final int id;
  _EqCounter(this.id);
  static int calls = 0;
  @override
  bool operator ==(Object other) {
    if (other is! _EqCounter) return false;
    calls++;
    return other.id == id;
  }

  @override
  int get hashCode => id;
  @override
  String toString() => '_EqCounter($id)';
}
