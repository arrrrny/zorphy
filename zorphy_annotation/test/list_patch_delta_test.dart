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
}
