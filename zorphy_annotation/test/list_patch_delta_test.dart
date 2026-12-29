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
}
