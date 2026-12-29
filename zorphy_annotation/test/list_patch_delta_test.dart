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
}
